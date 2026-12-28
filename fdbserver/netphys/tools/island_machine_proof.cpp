/*
 * island_machine_proof.cpp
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

// island_machine_proof GUEST_ELF
//
// What becomes of a cube or a world that is larger than the guest can hold: it is refused, and never quietly left out.
// The last that fits is the control: a proof that refused everything would fail there.
//
// And what the machine asks of a world that is late: as many steps as are owed, up to a bound, with each hand where it
// will be when they are shown. What is over the bound is counted as lost.
//
// And who may see: two players are both served, and a player who comes on a second session is served on that one alone.

#include "fdbserver/islandauthority/island_machine.h"
#include "fdbserver/islandauthority/island_physics.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

using namespace island_authority;

namespace {

int failures = 0;
void check(bool p_holds, std::string const& p_what) {
	std::printf("%s  %s\n", p_holds ? "PASS" : "FAIL", p_what.c_str());
	failures += p_holds ? 0 : 1;
}

constexpr uint32_t ZONE = 3, PLAYER = 7;
constexpr uint64_t SESSION = 1;

IslandMachine island_of(uint32_t p_cubes) {
	static PlantedDefects const no_defects;
	IslandMachine machine;
	machine.defects = &no_defects;
	IslandMachine::Event claimed;
	claimed.kind = IslandMachine::EventKind::claimed;
	claimed.zone = ZONE;
	claimed.has_world = true;
	for (uint32_t gid = 1; gid <= p_cubes; gid++) {
		netphys::EntityPacket pose;
		pose.gid = gid;
		pose.posUm[0] = (int64_t)gid * 1000000;
		claimed.restored.push_back({ 0, pose });
	}
	machine.handle_event(claimed);
	machine.bound[SESSION].player = PLAYER;
	return machine;
}

// Whether the grab is answered at once with an error. One that is taken waits for its transaction.
bool grab_refused(IslandMachine& r_machine, uint32_t p_gid) {
	size_t waiting = r_machine.pending_actions.size();
	IslandMachine::Event asked;
	asked.kind = IslandMachine::EventKind::request;
	asked.session = SESSION;
	asked.request.zone = ZONE;
	asked.request.player = PLAYER;
	asked.request.gid = p_gid;
	asked.request.action = netphys::OP_GRAB;
	std::vector<IslandMachine::Action> actions = r_machine.handle_event(asked);
	bool taken = r_machine.pending_actions.size() > waiting || r_machine.applying;
	return !taken && std::any_of(actions.begin(), actions.end(), [](IslandMachine::Action const& p_action) {
		return p_action.outcome == ANSWER_ERROR;
	});
}

bool finish(IslandPhysics& r_world) {
	IslandPhysics::Progress progress = IslandPhysics::Progress::running;
	while (progress == IslandPhysics::Progress::running) {
		progress = r_world.advance();
	}
	return progress == IslandPhysics::Progress::done;
}

void welcome(IslandMachine& r_machine, uint64_t p_session, uint32_t p_player) {
	IslandMachine::Event greeted;
	greeted.kind = IslandMachine::EventKind::greeted;
	greeted.session = p_session;
	greeted.outcome = ANSWER_COMMITTED;
	greeted.session_command = SessionCommand{ ZONE, p_player, 100 + p_session };
	r_machine.greeting = p_session;
	r_machine.handle_event(greeted);
}

// The sessions that are served after a first and a second one were welcomed.
std::vector<uint64_t> served(uint32_t p_first_player, uint32_t p_second_player) {
	IslandMachine machine = island_of(1);
	machine.bound.clear();
	welcome(machine, 1, p_first_player);
	welcome(machine, 2, p_second_player);
	std::vector<uint64_t> sessions;
	for (std::pair<const uint64_t, IslandMachine::Bound> const& entry : machine.bound) {
		sessions.push_back(entry.first);
	}
	return sessions;
}

// How many cubes the guest makes when it is asked for p_cubes, or 0 when it isn't asked.
size_t world_of(GuestProgram const& p_guest, uint32_t p_cubes) {
	std::unique_ptr<IslandPhysics> world = std::make_unique<IslandPhysics>();
	if (!world->load(p_guest, p_guest.name()) || !finish(*world)) {
		return ~(size_t)0;
	}
	WorldCommand reset{ WorldCommand::Kind::reset, p_cubes, {} };
	return world->begin_tick({ reset }) && finish(*world) ? world->result().cubes.size() : 0;
}

// The action that sets the world going, of a tick, or one with no steps.
IslandMachine::Action stepped_by_tick(IslandMachine& r_machine) {
	IslandMachine::Event due;
	due.kind = IslandMachine::EventKind::tick_due;
	for (IslandMachine::Action& action : r_machine.handle_event(due)) {
		if (action.kind == IslandMachine::ActionKind::step_world) {
			return action;
		}
	}
	IslandMachine::Action none;
	none.world_steps = 0;
	return none;
}
void world_done(IslandMachine& r_machine) {
	IslandMachine::Event done;
	done.kind = IslandMachine::EventKind::world_stepped;
	done.outcome = ANSWER_COMMITTED;
	r_machine.handle_event(done);
}

// p_late ticks pass while the world steps. The steps of the next one, and how many of the guest's steps before the hand
// it is told of the hand of the push was.
struct Owed {
	int steps = 0;
	uint64_t lost = 0;
	double hand_moved = 0;
};
Owed after_late(int p_late) {
	IslandMachine machine = island_of(1);
	machine.cubes[1].controller = PLAYER;
	world_done(machine); // the step the island began with
	stepped_by_tick(machine);
	netphys::EntityPacket push = machine.cubes[1].pose;
	push.classOwner = (uint32_t)netphys::CLASS_PROP << 24 | PLAYER;
	push.vel[0] = netphys_velocity_code_from_um_per_tick(62500);
	IslandMachine::Event pushed;
	pushed.kind = IslandMachine::EventKind::push;
	pushed.session = SESSION;
	pushed.packet = push;
	machine.handle_event(pushed);
	for (int tick = 0; tick < p_late; tick++) {
		check(stepped_by_tick(machine).world_steps == 0, "a world that steps is not stepped again");
	}
	world_done(machine);
	IslandMachine::Action action = stepped_by_tick(machine);
	double moves = netphys_velocity_um_per_tick_from_code(push.vel[0]);
	Owed owed{ action.world_steps, action.world_steps_lost, 0 };
	for (WorldCommand const& command : action.world_commands) {
		if (command.kind == WorldCommand::Kind::hand) {
			owed.hand_moved = (double)(command.pose.posUm[0] - push.posUm[0]) / moves;
		}
	}
	return owed;
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count != 2) {
		std::printf("usage: island_machine_proof GUEST_ELF\n");
		return 2;
	}
	IslandMachine full = island_of(WORLD_CUBES_MOST);
	check(full.outside_world.empty(), "an island of 200 cubes has them all in its world");
	IslandMachine over = island_of(WORLD_CUBES_MOST + 1);
	check(over.outside_world == std::vector<uint32_t>{ WORLD_CUBES_MOST + 1 },
	      "of 201 cubes the last is outside, and said to be");
	check(grab_refused(over, WORLD_CUBES_MOST + 1), "a grab of the 201st is answered with an error");
	check(!grab_refused(over, WORLD_CUBES_MOST), "control: a grab of the 200th is taken");

	check(served(101, 303) == std::vector<uint64_t>{ 1, 2 }, "two players are both served");
	check(served(101, 101) == std::vector<uint64_t>{ 2 }, "a player's second session takes the place of the first");

	Owed none = after_late(0), one = after_late(1), three = after_late(3);
	std::printf("measure: late by 0, 1 and 3 ticks: %d, %d and %d steps, %d, %d and %d lost, the hand moved by %.2f, "
	            "%.2f and %.2f steps\n",
	            none.steps,
	            one.steps,
	            three.steps,
	            (int)none.lost,
	            (int)one.lost,
	            (int)three.lost,
	            none.hand_moved,
	            one.hand_moved,
	            three.hand_moved);
	check(none.steps == 2 && none.lost == 0 && std::fabs(none.hand_moved - 1) < 0.01,
	      "a world in time takes two steps");
	check(one.steps == 4 && one.lost == 0 && std::fabs(one.hand_moved + 1) < 0.01,
	      "one that was late a tick takes four");
	check(three.steps == 4 && three.lost == 4,
	      "one that was late three ticks takes four, and four are lost and said to be");

	std::ifstream file(p_arguments[1], std::ios::binary);
	std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
	GuestProgram guest;
	guest.append(bytes.data(), bytes.size());
	check(world_of(guest, 257) == 0, "a world of 257 cubes is refused before the guest is asked");
	check(world_of(guest, 256) == 256, "control: a world of 256 is made");
	std::printf("island_machine_proof: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}

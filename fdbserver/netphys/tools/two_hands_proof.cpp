/*
 * two_hands_proof.cpp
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

// Two cubes that are each in a hand don't touch, so neither pushes the other away from its hand, and they part gently
// when one is let go inside the other. All else is as it was: with GUEST_BEFORE, the guest that had the contact, the
// same worlds have the same digests at each step. It also makes worlds with more cubes than one input of the guest
// holds places, and puts a hand on the last cube.
//
//   two_hands_proof GUEST_ELF [GUEST_BEFORE]

#include "fdbserver/islandauthority/world_command.h"
#include "fdbserver/islandauthority/island_physics.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <memory>
#include <string>
#include <vector>

using island_authority::operation_of;
using island_authority::WorldCommand;
using Kind = WorldCommand::Kind;

namespace {

constexpr double SIDE = 0.2, STEP = 1.0 / 64, FROM_HAND_MOST = 0.007;
constexpr uint64_t INSTRUCTIONS_MOST = 200000000000ull;

int failures = 0;
void check(bool p_holds, std::string const& p_what) {
	std::printf("%s  %s\n", p_holds ? "PASS" : "FAIL", p_what.c_str());
	std::fflush(stdout);
	failures += p_holds ? 0 : 1;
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

struct Place {
	double x = 0, y = 0, z = 0;
};

netphys::EntityPacket pose_at(uint32_t p_gid, Place const& p_place, Place const& p_speed = {}) {
	netphys::EntityPacket pose;
	pose.gid = p_gid;
	double place[3] = { p_place.x, p_place.y, p_place.z }, speed[3] = { p_speed.x, p_speed.y, p_speed.z };
	for (int axis = 0; axis < 3; axis++) {
		pose.posUm[axis] = (int64_t)std::llround(place[axis] * 1e6);
		pose.vel[axis] = netphys_velocity_code_from_um_per_tick(speed[axis] * 1e6 * STEP);
	}
	return pose;
}

struct World {
	using Core = netphys::NetphysCore<NoTransaction>;
	Driver driver;
	Core core{ driver };
	std::vector<netphys::CubePose> poses, before;
	std::vector<netphys::WorldOp> given;
	uint64_t digest = 0;

	bool make(std::vector<uint8_t> const& p_guest, std::vector<Place> const& p_places) {
		core.setGuest("mujoco-guest", "", (uint64_t)256 * 1024 * 1024, INSTRUCTIONS_MOST);
		if (!core.startResidentWorld(p_guest) || core.runWorldSlice(INSTRUCTIONS_MOST) != Core::WorldRun::AT_TICK) {
			return false;
		}
		give(Kind::reset, (uint32_t)p_places.size(), {});
		for (size_t index = 0; index < p_places.size(); index++) {
			give(Kind::place, (uint32_t)index + 1, p_places[index]);
		}
		return step();
	}
	void give(Kind p_kind, uint32_t p_gid, Place const& p_place, Place const& p_speed = {}) {
		given.push_back(operation_of(WorldCommand{ p_kind, p_gid, pose_at(p_gid, p_place, p_speed) }));
	}
	bool step() {
		before = poses;
		bool stepped = core.stepWorldTick(given, poses, digest) >= 0;
		given.clear();
		return stepped;
	}
	Place at(uint32_t p_gid) const {
		double const* place = poses[p_gid - 1].pos;
		return Place{ place[0], place[1], place[2] };
	}
	double speed(uint32_t p_gid) const { // of the last step
		double squared = 0;
		for (int axis = 0; axis < 3; axis++) {
			squared += std::pow(poses[p_gid - 1].pos[axis] - before[p_gid - 1].pos[axis], 2);
		}
		return std::sqrt(squared) / STEP;
	}
};

double apart(Place const& p_one, Place const& p_other) {
	return std::sqrt(std::pow(p_one.x - p_other.x, 2) + std::pow(p_one.y - p_other.y, 2) +
	                 std::pow(p_one.z - p_other.z, 2));
}

// Three cubes side by side, each in a hand with its own speed, for ten seconds: how far one is from its hand at most.
double three_hands(std::vector<uint8_t> const& p_guest, double const (&p_speeds)[3]) {
	World world;
	if (!world.make(p_guest, { { 0, 1.2, 0 }, { SIDE, 1.2, 0 }, { 2 * SIDE, 1.2, 0 } })) {
		return 1e9;
	}
	double most = 0;
	for (int step = 0; step < 640; step++) {
		for (uint32_t gid = 1; gid <= 3; gid++) {
			double speed = p_speeds[gid - 1];
			Place hand{ (gid - 1) * SIDE + speed * step * STEP, 1.2, 0 };
			if (step == 0) {
				world.give(Kind::take, gid, hand);
			}
			world.give(Kind::hand, gid, hand, { speed, 0, 0 });
		}
		if (!world.step()) {
			return 1e9;
		}
		for (uint32_t gid = 1; gid <= 3; gid++) {
			most = std::max(most,
			                apart(world.at(gid), { (gid - 1) * SIDE + p_speeds[gid - 1] * step * STEP, 1.2, 0 }));
		}
	}
	return most;
}

struct Parted {
	bool ran = false;
	double fastest = 0, apart = 0, high = 0;
};
// One cube held still, and another in a hand p_offset from it that comes to rest there. Then the second is let go, or
// both are. What gravity gives a cube that falls from the hands' height is below the limit.
Parted let_go_inside(std::vector<uint8_t> const& p_guest, Place const& p_offset, bool p_both) {
	Parted parted;
	World world;
	constexpr double HEIGHT = 0.35;
	Place held{ 0, HEIGHT, 0 }, from{ 0.6, HEIGHT, 0 }, inside{ p_offset.x, HEIGHT + p_offset.y, p_offset.z };
	if (!world.make(p_guest, { held, from })) {
		return parted;
	}
	for (int step = 0; step < 64 * 5; step++) {
		if (step == 0) {
			world.give(Kind::take, 1, held);
			world.give(Kind::take, 2, from);
		}
		bool let_go = step >= 96;
		if (step == 96) {
			world.give(Kind::let_go, 2, inside);
			if (p_both) {
				world.give(Kind::let_go, 1, held);
			}
		}
		if (!let_go || !p_both) {
			world.give(Kind::hand, 1, held);
		}
		if (!let_go) {
			double share = std::min(1.0, step / 32.0);
			Place hand{ from.x + (inside.x - from.x) * share, from.y + (inside.y - from.y) * share, inside.z * share };
			Place speed;
			if (step < 32) {
				speed = Place{ (inside.x - from.x) * 2, (inside.y - from.y) * 2, inside.z * 2 };
			}
			world.give(Kind::hand, 2, hand, speed);
		}
		if (!world.step()) {
			return parted;
		}
		if (let_go) {
			parted.fastest = std::max({ parted.fastest, world.speed(2), p_both ? world.speed(1) : 0 });
			parted.high = std::max(parted.high, world.at(2).y - inside.y);
		}
	}
	parted.apart = apart(world.at(1), world.at(2));
	parted.ran = true;
	return parted;
}

// A cube in a hand goes through a row of loose ones on the floor.
void check_push(std::vector<uint8_t> const& p_guest) {
	World world;
	if (!world.make(p_guest, { { -1, 0.11, 0 }, { 0, 0.1, 0 }, { 0.5, 0.1, 0.05 } })) {
		check(false, "the guest runs");
		return;
	}
	double nearest = 1e9;
	for (int step = 0; step < 128; step++) {
		Place hand{ -1 + 2 * step * STEP, 0.11, 0 };
		if (step == 0) {
			world.give(Kind::take, 1, hand);
		}
		world.give(Kind::hand, 1, hand, { 2, 0, 0 });
		if (!world.step()) {
			check(false, "the guest runs");
			return;
		}
		nearest = std::min({ nearest, apart(world.at(1), world.at(2)), apart(world.at(1), world.at(3)) });
	}
	std::printf("measure: a held cube at 2 m/s through two loose ones: they go %.2f and %.2f m, never nearer than "
	            "%.3f m\n",
	            apart(world.at(2), { 0, 0.1, 0 }),
	            apart(world.at(3), { 0.5, 0.1, 0.05 }),
	            nearest);
	check(apart(world.at(2), { 0, 0.1, 0 }) > 0.2 && apart(world.at(3), { 0.5, 0.1, 0.05 }) > 0.2 && nearest > 0.15,
	      "a held cube still pushes the loose ones");
}

// 27 cubes fall in a heap and sleep; one of them is taken, carried through the others and thrown back.
bool same_as_before(std::vector<uint8_t> const& p_guest, std::vector<uint8_t> const& p_before, bool p_held) {
	World worlds[2];
	std::vector<Place> places;
	for (int index = 0; index < 27; index++) {
		places.push_back({ (index % 3) * 0.19, 0.3 + (index / 9) * 0.25, (index / 3 % 3) * 0.22 });
	}
	if (!worlds[0].make(p_guest, places) || !worlds[1].make(p_before, places)) {
		return false;
	}
	for (int step = 0; step < 256; step++) {
		for (World& world : worlds) {
			Place hand{ std::sin(step * 0.05), 0.4 + 0.2 * std::cos(step * 0.03), 0.2 };
			Place speed{ std::cos(step * 0.05) * 3.2, 0, 0 };
			if (p_held && step == 64) {
				world.give(Kind::take, 5, hand);
			}
			if (p_held && step >= 64 && step < 192) {
				world.give(Kind::hand, 5, hand, speed);
			}
			if (p_held && step == 192) {
				world.give(Kind::let_go, 5, hand, { 4, 2, 0 });
			}
			if (!world.step()) {
				return false;
			}
		}
		if (worlds[0].digest != worlds[1].digest) {
			std::printf("measure: another digest at step %d\n", step);
			return false;
		}
	}
	return true;
}

void check_large_world(std::vector<uint8_t> const& p_guest, uint32_t p_cubes) {
	World world;
	std::vector<Place> places;
	for (uint32_t index = 0; index < p_cubes; index++) {
		places.push_back({ (index % 40) * 0.5, 0.1, (index / 40) * 0.5 });
	}
	std::string name = "a world of " + std::to_string(p_cubes);
	if (!world.make(p_guest, places) || world.poses.size() != p_cubes) {
		check(false, name + " is made");
		return;
	}
	bool placed = true;
	for (uint32_t gid = 1; gid <= p_cubes; gid++) {
		placed = placed && apart(world.at(gid), places[gid - 1]) < 1e-6 && world.poses[gid - 1].gid == gid;
	}
	check(placed, name + " is made in one step, each cube at its place");
	Place last = places.back();
	for (int step = 0; step < 64; step++) {
		Place hand{ last.x + 2 * step * STEP, 0.8, last.z };
		if (step == 0) {
			world.give(Kind::take, p_cubes, hand);
		}
		world.give(Kind::hand, p_cubes, hand, { 2, 0, 0 });
		if (!world.step()) {
			check(false, name + " steps");
			return;
		}
	}
	check(apart(world.at(p_cubes), { last.x + 2 * 63 * STEP, 0.8, last.z }) < 0.05, "its last cube follows a hand");
}

std::vector<uint8_t> bytes_of(char const* p_path) {
	std::ifstream file(p_path, std::ios::binary);
	return std::vector<uint8_t>((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count != 2 && p_count != 3) {
		std::printf("usage: two_hands_proof GUEST_ELF [GUEST_BEFORE]\n");
		return 2;
	}
	std::vector<uint8_t> guest = bytes_of(p_arguments[1]), before;
	if (p_count == 3) {
		before = bytes_of(p_arguments[2]);
	}
	struct Case {
		char const* what;
		double speeds[3];
	};
	double before_most = 0;
	for (Case const& hands : { Case{ "the first leaves the others", { -4, 0, 0 } },
	                           Case{ "the first goes through the others", { 4, 0, 0 } },
	                           Case{ "the others go through the first", { 0, -4, -4 } },
	                           Case{ "all go one way", { 4, 4, 4 } } }) {
		double most = three_hands(guest, hands.speeds);
		std::printf("measure: three held cubes, %s: %.1f mm from a hand at most\n", hands.what, most * 1000);
		check(most <= FROM_HAND_MOST, "each stays at its hand");
		if (!before.empty()) {
			before_most = std::max(before_most, three_hands(before, hands.speeds));
		}
	}
	if (!before.empty()) {
		check(before_most > 1, "control: with the contact one was " + std::to_string(before_most) + " m away");
	}
	for (bool both : { false, true }) {
		for (Place const& offset : { Place{ 0, 0, 0 },
		                             Place{ 0.001, 0, 0 },
		                             Place{ 0.05, 0, 0 },
		                             Place{ 0.1, 0.03, 0.02 },
		                             Place{ 0.19, 0, 0 },
		                             Place{ 0, 0.1, 0 },
		                             Place{ 0, -0.1, 0 },
		                             Place{ 0.07, 0.02, 0.09 } }) {
			Parted parted = let_go_inside(guest, offset, both);
			std::printf("measure: %s let go %.0f, %.0f, %.0f mm from the other: %.2f m/s at most, %.0f mm up, %.3f m "
			            "apart after\n",
			            both ? "both" : "one",
			            offset.x * 1000,
			            offset.y * 1000,
			            offset.z * 1000,
			            parted.fastest,
			            parted.high * 1000,
			            parted.apart);
			// The hands are still, so the limit is that of the drag-launch spike's S1: 1 m/s over the hand's speed, and
			// what a fall from their height adds.
			check(parted.ran && parted.fastest <= 1 + std::sqrt(2 * 9.81 * 0.35), "they part without a launch");
			check(parted.ran && parted.apart >= 0.19, "and are apart afterwards");
		}
	}
	check_push(guest);
	check_large_world(guest, 255);
	check_large_world(guest, 257);
	check_large_world(guest, 1000);
	if (!before.empty()) {
		check(same_as_before(guest, before, false), "with nothing held each step is bit for bit as it was");
		check(same_as_before(guest, before, true), "and with one cube held");
	}
	std::printf("two_hands_proof: %s\n", failures == 0 ? "PASS" : "FAIL");
	return failures == 0 ? 0 : 1;
}

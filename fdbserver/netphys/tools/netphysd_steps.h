/*
 * netphysd_steps.h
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

// A run of netphysd's step: a scene of stacked cubes that falls, one cube grabbed, carried through the others by pushes
// and thrown. The hands are netphysd's (NetphysHold.h), the steps are NetphysCore::stepWorldTick, one for each 1/64 s,
// and what is kept is what a client is sent: netphysd's frame of each cube, and the guest's digest.
//
// Only what NetphysCore had at f734a880 is used here, so that the same file compiles against that commit's headers.
// That is where netphysd_steps_f734a880.txt comes from.
#ifndef FDBSERVER_NETPHYS_TOOLS_NETPHYSD_STEPS_H
#define FDBSERVER_NETPHYS_TOOLS_NETPHYSD_STEPS_H

#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/NetphysHold.h"
#include "fdbserver/netphys/NetphysSnapshot.h"
#include "fdbserver/netphys/Sha256.h"

#include <algorithm>
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace netphysd_steps {

constexpr uint32_t CUBES = 32;
constexpr uint64_t TICKS = 200; // of the island, two steps each
constexpr uint32_t PLAYER = 7;
constexpr uint32_t HELD = 1;
constexpr uint64_t GRAB_TICK = 40, RELEASE_TICK = 90, PUSH_EVERY = 3;
constexpr uint64_t CHANGED_TICK = GRAB_TICK + PUSH_EVERY; // when a planted push is a millimetre elsewhere

struct NoTransaction {
	template <class T>
	using Result = T;
};
struct Driver final : netphys::IIoDriver { // a clock and draws that the guest must not depend on
	uint64_t clock = 0;
	uint64_t now_us() override { return clock += 977; }
	void entropy_feed(const uint8_t*, size_t) override {}
	void random_fill(uint8_t* r_buffer, size_t p_count) override { std::memset(r_buffer, 0xa5, p_count); }
	size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
	void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
};

inline std::vector<netphys::EntityPacket> scene() {
	std::vector<netphys::EntityPacket> poses;
	for (uint32_t gid = 1; gid <= CUBES; gid++) {
		netphys::EntityPacket pose;
		pose.gid = gid;
		uint32_t at = gid - 1;
		pose.posUm[0] = (int64_t)(at % 4) * 230000 + (int64_t)(at / 16) * 31000;
		pose.posUm[1] = 500000 + (int64_t)(at / 16) * 260000;
		pose.posUm[2] = (int64_t)(at / 4 % 4) * 230000;
		pose.rot[2] = (int16_t)(at * 300);
		poses.push_back(pose);
	}
	return poses;
}

inline bool pushes_at(uint64_t p_tick) {
	return p_tick >= GRAB_TICK && p_tick < RELEASE_TICK && (p_tick - GRAB_TICK) % PUSH_EVERY == 0;
}
inline netphys::EntityPacket push_at(uint64_t p_tick, bool p_changed = false) {
	netphys::EntityPacket push;
	push.gid = HELD;
	push.classOwner = PLAYER;
	push.posUm[0] = (int64_t)(p_tick - GRAB_TICK) * 25000 + (p_changed && p_tick == CHANGED_TICK ? 1000 : 0);
	push.posUm[1] = 300000;
	push.posUm[2] = 200000;
	push.vel[0] = netphys_velocity_code_from_um_per_tick(12500);
	push.rot[2] = (int16_t)((p_tick - GRAB_TICK) * 200);
	return push;
}

struct Tick {
	uint64_t digest = 0;
	std::vector<netphys::EntityPacket> frames;
	std::vector<bool> asleep;
};

// Every tick, or fewer when the guest failed.
inline std::vector<Tick> run(std::vector<uint8_t> const& p_guest, bool p_changed = false) {
	using Core = netphys::NetphysCore<NoTransaction>;
	Driver driver;
	std::vector<Tick> ticks;
	std::unique_ptr<netphys::FlowRV> machine = std::make_unique<netphys::FlowRV>();
	machine->STACK_BYTES = (uint64_t)256 * 1024 * 1024;
	if (!machine->loadElf(p_guest)) {
		return ticks;
	}
	machine->begin(driver);
	if (machine->runSlice(driver, 8000000000ull) != netphys::FlowRV::R_TICK) {
		return ticks;
	}
	Core core(driver);
	core.setGuest("mujoco-guest", "", (uint64_t)256 * 1024 * 1024, 8000000000ull);
	core.attachWorld(std::move(machine));

	std::vector<netphys::CubePose> poses;
	std::vector<netphys::CubePose> before;
	uint64_t digest = 0;
	std::vector<netphys::WorldOp> start(1);
	start[0].opcode = netphys::WORLD_RESET;
	start[0].p[0] = CUBES;
	for (netphys::EntityPacket const& pose : scene()) {
		netphys::WorldOp place;
		place.opcode = netphys::WORLD_PLACE;
		place.gid = pose.gid;
		for (int axis = 0; axis < 3; axis++) {
			place.p[axis] = (double)pose.posUm[axis] / 1e6;
		}
		double turn[4];
		netphys::decodeRotSwingTwist(pose.rot, turn);
		std::copy(std::begin(turn), std::end(turn), place.p + 3);
		start.push_back(place);
	}
	if (core.stepWorldTick(start, poses, digest) < 0) {
		return ticks;
	}
	netphys::HeldHands held;
	for (uint64_t tick = 1; tick <= TICKS; tick++) {
		std::vector<netphys::WorldOp> committed;
		if (tick == GRAB_TICK) {
			netphys::CubePose const& pose = poses[HELD - 1];
			netphys::beginHold(held, HELD, PLAYER, pose.pos, pose.quat);
			netphys::appendGrabOps(HELD, pose.pos, pose.quat, committed);
		}
		if (pushes_at(tick)) {
			netphys::EntityPacket push = push_at(tick, p_changed);
			netphys::moveHandToPush(held, push);
			netphys::appendPushOps(held, push, committed);
		}
		if (tick == RELEASE_TICK) {
			committed.push_back(netphys::releaseHold(held, HELD));
		}
		for (int step = 0; step < 2; step++) {
			before = poses;
			std::vector<netphys::WorldOp> operations =
			    netphys::islandTickOps(held, step == 0 ? committed : std::vector<netphys::WorldOp>());
			if (core.stepWorldTick(operations, poses, digest) < 0) {
				return ticks;
			}
		}
		Tick state;
		state.digest = digest;
		for (size_t index = 0; index < poses.size(); index++) {
			state.frames.push_back(
			    netphys::frameOfCubeMotion(0,
			                               netphys::frameSampleOfCube(held, before[index], poses[index]),
			                               before[index],
			                               poses[index],
			                               netphys::CubeAuthority{}));
			state.asleep.push_back((poses[index].flags & 1) != 0);
		}
		ticks.push_back(state);
	}
	return ticks;
}

// One line of a tick: its number, the guest's digest, and the SHA-256 of the bytes of its frames.
inline std::string line_of(size_t p_tick, Tick const& p_state) {
	netphys::Sha256 hash;
	for (netphys::EntityPacket const& frame : p_state.frames) {
		uint8_t bytes[netphys::ENTITY_PACKET_BYTES];
		netphys::encodeEntityPacket(frame, bytes);
		hash.update(bytes, sizeof bytes);
	}
	uint8_t digest[32];
	hash.finish(digest);
	char text[128];
	int count = std::snprintf(text, sizeof text, "%zu %016" PRIx64 " ", p_tick, p_state.digest);
	std::string line(text, (size_t)count);
	for (uint8_t byte : digest) {
		std::snprintf(text, sizeof text, "%02x", byte);
		line += text;
	}
	return line;
}

} // namespace netphysd_steps

#endif

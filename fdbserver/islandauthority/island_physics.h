/*
 * island_physics.h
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

// The physics world of one island: the guest that netphysd runs (guests/avbd), on netphysd's own core
// (NetphysCore.h), taken a slice at a time. It names no Flow type, so a tool can hold it against netphysd's tick.
//
// The guest's step is 1/64 s and the island's tick is 1/32 s, so a tick is two steps. The first takes the tick's
// commands, and in the second the guest carries each hand on by itself, as it does between a holder's pushes.
//
// The same commands from the same start give the same cubes and digest, bit for bit, whatever the slices are. The guest
// uses no clock and no chance, and what it draws is a constant.
#ifndef FDBSERVER_ISLANDAUTHORITY_ISLAND_PHYSICS_H
#define FDBSERVER_ISLANDAUTHORITY_ISLAND_PHYSICS_H

#include "fdbserver/islandauthority/world_command.h"
#include "fdbserver/netphys/NetphysCore.h"
#include "fdbserver/netphys/NetphysHold.h"
#include "fdbserver/netphys/NetphysSnapshot.h"
#include "fdbserver/netphys/Sha256.h"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <deque>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace island_authority {

// A guest's bytes as they are read, hashed a piece at a time so that no piece holds the thread up.
class GuestProgram {
public:
	void append(const uint8_t* p_bytes, size_t p_count) {
		bytes.insert(bytes.end(), p_bytes, p_bytes + p_count);
		hash.update(p_bytes, p_count);
	}
	std::vector<uint8_t> const& program() const { return bytes; }
	// The SHA-256 of the bytes, in hexadecimal: what a guest is named by.
	std::string name() const {
		netphys::Sha256 ended = hash;
		uint8_t digest[32];
		ended.finish(digest);
		std::string text;
		for (uint8_t byte : digest) {
			text += "0123456789abcdef"[byte >> 4];
			text += "0123456789abcdef"[byte & 15];
		}
		return text;
	}

private:
	std::vector<uint8_t> bytes;
	netphys::Sha256 hash;
};

inline netphys::WorldOp operation_of(WorldCommand const& p_command) {
	using Kind = WorldCommand::Kind;
	NetphysMotionSample sample = {};
	for (int axis = 0; axis < 3; axis++) {
		sample.positionMicrometres[axis] = p_command.pose.posUm[axis];
		sample.velocityCodes[axis] = p_command.pose.vel[axis];
		sample.rotationCodes[axis] = p_command.pose.rot[axis];
	}
	netphys::WorldOp operation;
	operation.gid = p_command.gid;
	switch (p_command.kind) {
	case Kind::reset:
		operation.opcode = netphys::WORLD_RESET;
		operation.p[0] = (double)p_command.gid;
		operation.gid = 0;
		break;
	case Kind::place: {
		operation.opcode = netphys::WORLD_PLACE;
		double turn[4];
		netphys::decodeRotSwingTwist(p_command.pose.rot, turn);
		for (int axis = 0; axis < 3; axis++) {
			operation.p[axis] = (double)p_command.pose.posUm[axis] / 1e6;
		}
		for (int component = 0; component < 4; component++) {
			operation.p[3 + component] = turn[component];
		}
		break;
	}
	case Kind::take:
		std::fill(std::begin(sample.velocityCodes), std::end(sample.velocityCodes), (int16_t)0);
		operation = netphys::holdSampleOp(p_command.gid, NETPHYS_HOLD_SAMPLE_GRAB, sample);
		break;
	case Kind::hand:
		operation = netphys::holdSampleOp(p_command.gid, NETPHYS_HOLD_SAMPLE_PUSH, sample);
		break;
	case Kind::move:
	case Kind::let_go:
		operation.opcode = netphys::WORLD_THROW;
		for (int axis = 0; axis < 3; axis++) {
			operation.p[axis] =
			    netphys_velocity_um_per_tick_from_code(p_command.pose.vel[axis]) * (double)netphys::TICK_HZ / 1e6;
			if (p_command.kind == Kind::move) {
				operation.p[3 + axis] =
				    (double)spin_of(p_command.pose, axis) / netphys::ANGULAR_VELOCITY_CODES_PER_RADIAN_PER_SECOND;
			}
		}
		break;
	}
	return operation;
}

class IslandPhysics {
public:
	// A slice is counted in the guest's instructions and not in time, so a run in the simulator is the same run each
	// time. It is what everything else on the process's one thread may have to wait for: about a millisecond out of a
	// tick of 31 ms, where a guest that is interpreted does some 60 million a second and a translated one ten times
	// that (flowrv_native_differential speed). The last few hundred of a slice are always interpreted, so a translated
	// guest is not to be cut as often as an interpreted one.
	static constexpr uint64_t SLICE_INSTRUCTIONS = 50000;
	static constexpr uint64_t SLICE_INSTRUCTIONS_TRANSLATED = 600000;
	static constexpr uint64_t RUN_INSTRUCTIONS_MOST = 8000000000;

	enum class Progress { running, done, failed };

	IslandPhysics() : core(no_driver) {}
	IslandPhysics(IslandPhysics const&) = delete;
	IslandPhysics& operator=(IslandPhysics const&) = delete;

	// Loads a guest, which is done when advance() says so. False when the bytes are not the ones p_name names by their
	// SHA-256, or are no guest: nothing of them has run then.
	// p_translated is the same guest as C++, or null for one that is interpreted.
	bool load(GuestProgram const& p_program,
	          std::string_view p_name,
	          netphys::FlowRV::NativeProgram const* p_translated = nullptr) {
		loaded = false;
		run_began = 0;
		if (p_program.name() != p_name || (p_translated != nullptr && p_translated->sha256() != p_name) ||
		    !core.startResidentWorld(p_program.program())) {
			return false;
		}
		core.useTranslated(p_translated);
		is_translated = p_translated != nullptr;
		loading = true;
		running = true;
		return true;
	}

	// Begins a tick, which is done when advance() says so. A new world is made in a step of its own, in which nothing
	// moves.
	bool begin_tick(std::vector<WorldCommand> const& p_commands, int p_steps = STEPS_A_TICK) {
		if (!loaded || running) {
			return false;
		}
		std::vector<netphys::WorldOp> world;
		std::deque<std::vector<netphys::WorldOp>> steps((size_t)std::clamp(p_steps, 1, STEPS_A_TICK_MOST));
		size_t most = core.worldOpsMost();
		size_t filling = 0;
		for (WorldCommand const& command : p_commands) {
			if (command.kind == WorldCommand::Kind::reset || command.kind == WorldCommand::Kind::place) {
				world.push_back(operation_of(command));
				continue;
			}
			// What one input doesn't hold goes with the tick's next step.
			if (steps[filling].size() >= most && filling + 1 < steps.size()) {
				filling++;
			}
			steps[filling].push_back(operation_of(command));
		}
		inputs = std::move(steps);
		if (!world.empty()) {
			inputs.push_front(std::move(world));
		}
		return next_input();
	}

	// Runs at most p_instructions of the guest.
	Progress advance() { return advance(is_translated ? SLICE_INSTRUCTIONS_TRANSLATED : SLICE_INSTRUCTIONS); }
	Progress advance(uint64_t p_instructions) {
		using WorldRun = netphys::NetphysCore<NoTransaction>::WorldRun;
		if (!running) {
			return Progress::failed;
		}
		WorldRun run = core.runWorldSlice(p_instructions);
		if (run == WorldRun::RUNNING && instructions() - run_began <= RUN_INSTRUCTIONS_MOST) {
			return Progress::running;
		}
		if (run != WorldRun::AT_TICK) {
			return fail();
		}
		if (loading) {
			loading = false;
			running = false;
			loaded = true;
			return Progress::done;
		}
		poses_before = std::move(poses);
		if (core.readWorldPoses(poses, digest) < 0) {
			return fail();
		}
		if (!inputs.empty()) {
			return next_input() ? Progress::running : fail();
		}
		running = false;
		return Progress::done;
	}

	// The cubes as the last tick left them.
	WorldTick result() const {
		WorldTick tick;
		tick.digest = digest;
		for (size_t index = 0; index < poses.size() && poses_before.size() == poses.size(); index++) {
			netphys::CubePose const& pose = poses[index];
			NetphysMotionSample sample = netphys::motionSample(poses_before[index], pose);
			WorldCube cube;
			cube.gid = pose.gid;
			cube.asleep = (pose.flags & 1) != 0;
			for (int axis = 0; axis < 3; axis++) {
				cube.position[axis] = sample.positionMicrometres[axis];
				cube.velocity[axis] = sample.velocityCodes[axis];
				cube.rotation[axis] = sample.rotationCodes[axis];
			}
			netphys::angularVelocityCodes(poses_before[index], pose, cube.angular_velocity);
			tick.cubes.push_back(cube);
		}
		return tick;
	}
	uint64_t instructions() const { return core.worldInstructions(); }

private:
	// The core's transactions are netphysd's. Here nothing of the world is read or written but by the island's span.
	struct NoTransaction {
		template <class T>
		using Result = T;
	};
	struct NoDriver final : netphys::IIoDriver {
		uint64_t now_us() override { return 0; }
		void entropy_feed(const uint8_t*, size_t) override {}
		void random_fill(uint8_t* r_buffer, size_t p_count) override { std::memset(r_buffer, 0, p_count); }
		size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
		void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
	};

	bool next_input() {
		run_began = instructions();
		running = core.startWorldTick(inputs.front());
		inputs.pop_front();
		return running;
	}
	Progress fail() {
		running = false;
		loaded = false;
		return Progress::failed;
	}

	NoDriver no_driver;
	netphys::NetphysCore<NoTransaction> core;
	std::vector<netphys::CubePose> poses; // by gid, as of the last step
	std::vector<netphys::CubePose> poses_before; // and of the one before it
	uint64_t digest = 0;
	std::deque<std::vector<netphys::WorldOp>> inputs; // of the tick being taken: the steps not begun
	uint64_t run_began = 0; // the count of instructions when the running step began
	bool is_translated = false;
	bool loading = false;
	bool loaded = false;
	bool running = false;
};

} // namespace island_authority

#endif

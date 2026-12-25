/*
 * island_world.cpp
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

#include "fdbserver/islandauthority/island_world.h"

#include "fdbserver/netphys/NetphysHold.h"
#include "fdbserver/netphys/NetphysSnapshot.h"
#include "fdbserver/workloads/NetphysFlowTxn.h"
#include "flow/CoroUtils.h"
#include "flow/Trace.h"

#include <openssl/evp.h>

#include <algorithm>
#include <cstring>

namespace island_authority {

namespace {

constexpr int GUEST_CHUNKS_A_READ = 1000;
constexpr uint64_t GUEST_ARENA_BYTES = (uint64_t)256 * 1024 * 1024;

// The guest uses no clock, network or chance. What it draws is a constant, so the same commands give the same world.
struct NoDriver final : netphys::IIoDriver {
	uint64_t now_us() override { return 0; }
	void entropy_feed(const uint8_t*, size_t) override {}
	void random_fill(uint8_t* r_buffer, size_t p_count) override { std::memset(r_buffer, 0, p_count); }
	size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
	void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
};
NoDriver no_driver;

std::string sha256_hexadecimal(std::vector<uint8_t> const& p_bytes) {
	unsigned char digest[EVP_MAX_MD_SIZE];
	unsigned int length = 0;
	EVP_Digest(p_bytes.data(), p_bytes.size(), digest, &length, EVP_sha256(), nullptr);
	std::string text;
	for (unsigned int index = 0; index < length; index++) {
		text += "0123456789abcdef"[digest[index] >> 4];
		text += "0123456789abcdef"[digest[index] & 15];
	}
	return text;
}

NetphysMotionSample sample_of(netphys::EntityPacket const& p_packet) {
	NetphysMotionSample sample = {};
	for (int axis = 0; axis < 3; axis++) {
		sample.positionMicrometres[axis] = p_packet.posUm[axis];
		sample.velocityCodes[axis] = p_packet.vel[axis];
		sample.rotationCodes[axis] = p_packet.rot[axis];
	}
	return sample;
}

netphys::WorldOp operation_of(IslandMachine::WorldCommand const& p_command) {
	using Kind = IslandMachine::WorldCommand::Kind;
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
		operation = netphys::holdSampleOp(p_command.gid, NETPHYS_HOLD_SAMPLE_GRAB, sample_of(p_command.pose));
		for (int axis = 0; axis < 3; axis++) {
			operation.sample.velocityCodes[axis] = 0;
		}
		break;
	case Kind::hand:
		operation = netphys::holdSampleOp(p_command.gid, NETPHYS_HOLD_SAMPLE_PUSH, sample_of(p_command.pose));
		break;
	case Kind::let_go:
		operation.opcode = netphys::WORLD_THROW;
		for (int axis = 0; axis < 3; axis++) {
			operation.p[axis] =
			    netphys_velocity_um_per_tick_from_code(p_command.pose.vel[axis]) * (double)netphys::TICK_HZ / 1e6;
		}
		break;
	}
	return operation;
}

} // namespace

Future<bool> IslandWorld::run() {
	uint64_t began = machine.instrs;
	for (;;) {
		netphys::FlowRV::RunR result = machine.runSlice(no_driver, SLICE_INSTRUCTIONS);
		if (result == netphys::FlowRV::R_TICK) {
			co_return true;
		}
		if (result != netphys::FlowRV::R_BUDGET || machine.instrs - began > STEP_INSTRUCTIONS_MOST) {
			co_return false;
		}
		co_await yield();
	}
}

Future<bool> IslandWorld::begin(std::vector<uint8_t> p_program) {
	machine.STACK_BYTES = GUEST_ARENA_BYTES;
	if (!machine.loadElf(p_program)) {
		co_return false;
	}
	machine.begin(no_driver);
	bool ready = co_await run();
	co_return ready;
}

Future<bool> IslandWorld::feed(std::vector<netphys::WorldOp> p_operations) {
	using namespace netphys::world_wire;
	std::vector<uint8_t> input(IN_HEADER + p_operations.size() * (size_t)OP_BYTES, 0);
	putU32(&input[0], IN_MAGIC);
	putU32(&input[4], (uint32_t)p_operations.size());
	for (size_t index = 0; index < p_operations.size(); index++) {
		putWorldOp(&input[IN_HEADER + index * (size_t)OP_BYTES], p_operations[index]);
	}
	if (input.size() > machine.tickInCap || !machine.writeGuest(machine.tickInPtr, input.data(), input.size())) {
		co_return false;
	}
	machine.resumeTick((int64_t)input.size());
	bool ran = co_await run();
	co_return ran&& read_poses();
}

bool IslandWorld::read_poses() {
	using namespace netphys::world_wire;
	std::vector<uint8_t> output(machine.tickOutLen);
	if (output.size() < (size_t)OUT_HEADER || !machine.readGuest(machine.tickOutPtr, output.data(), output.size()) ||
	    getU32(&output[0]) != OUT_MAGIC) {
		return false;
	}
	poses_before = std::move(poses);
	poses.clear();
	uint32_t count = getU32(&output[8]);
	for (uint32_t index = 0; index < count && OUT_HEADER + (size_t)(index + 1) * POSE_BYTES <= output.size(); index++) {
		const uint8_t* record = &output[OUT_HEADER + (size_t)index * POSE_BYTES];
		netphys::CubePose pose;
		for (int axis = 0; axis < 3; axis++) {
			pose.pos[axis] = getF64(record + (size_t)axis * 8);
		}
		for (int component = 0; component < 4; component++) {
			pose.quat[component] = getF64(record + 24 + (size_t)component * 8);
		}
		pose.gid = getU32(record + 56);
		pose.flags = getU32(record + 60);
		poses.push_back(pose);
	}
	steps++;
	return true;
}

Future<Optional<std::vector<IslandMachine::WorldCube>>> IslandWorld::tick(
    std::vector<IslandMachine::WorldCommand> p_commands) {
	using Kind = IslandMachine::WorldCommand::Kind;
	std::vector<netphys::WorldOp> places;
	std::vector<netphys::WorldOp> operations;
	for (IslandMachine::WorldCommand const& command : p_commands) {
		bool of_new_world = command.kind == Kind::reset || command.kind == Kind::place;
		(of_new_world ? places : operations).push_back(operation_of(command));
	}
	// The guest makes a new world in a step of its own, in which nothing moves.
	if (!places.empty() && !co_await feed(places)) {
		co_return Optional<std::vector<IslandMachine::WorldCube>>();
	}
	for (int step = 0; step < STEPS_A_TICK; step++) {
		if (!co_await feed(step == 0 ? operations : std::vector<netphys::WorldOp>())) {
			co_return Optional<std::vector<IslandMachine::WorldCube>>();
		}
	}
	std::vector<IslandMachine::WorldCube> cubes;
	for (size_t index = 0; index < poses.size() && poses_before.size() == poses.size(); index++) {
		netphys::CubePose const& pose = poses[index];
		IslandMachine::WorldCube cube;
		cube.gid = pose.gid;
		cube.asleep = (pose.flags & 1) != 0;
		// Velocity codes are of a step, and not of a tick, on the wire as well.
		NetphysMotionSample sample = netphys::motionSample(poses_before[index], pose);
		for (int axis = 0; axis < 3; axis++) {
			cube.position[axis] = sample.positionMicrometres[axis];
			cube.velocity[axis] = sample.velocityCodes[axis];
			cube.rotation[axis] = sample.rotationCodes[axis];
		}
		netphys::angularVelocityCodes(poses_before[index], pose, cube.angular_velocity);
		cubes.push_back(cube);
	}
	co_return cubes;
}

Future<std::vector<uint8_t>> read_guest(Database p_database) {
	std::vector<uint8_t> program;
	std::string name;
	Key next;
	Key end;
	bool more = true;
	while (more) {
		Transaction transaction(p_database);
		for (;;) {
			Error failure;
			try {
				if (name.empty()) {
					std::string key = guest_key();
					Optional<Value> row = co_await transaction.get(Key(StringRef(key)));
					if (!row.present()) {
						co_return std::vector<uint8_t>();
					}
					name = row.get().toString();
					std::string first = netphys::releng::encodeTuple({ "asset", "mujoco-guest", name });
					std::string last = netphys::releng::strinc(first);
					next = Key(StringRef(first));
					end = Key(StringRef(last));
				}
				RangeResult chunks = co_await transaction.getRange(KeyRangeRef(next, end), GUEST_CHUNKS_A_READ);
				for (KeyValueRef const& chunk : chunks) {
					program.insert(program.end(), chunk.value.begin(), chunk.value.end());
				}
				more = !chunks.empty();
				if (more) {
					next = keyAfter(chunks.back().key);
				}
				break;
			} catch (Error& error) {
				failure = error;
			}
			co_await transaction.onError(failure);
		}
	}
	if (sha256_hexadecimal(program) != name) {
		TraceEvent(SevWarnAlways, "IslandAuthority_GuestNotAsNamed")
		    .detail("Name", name)
		    .detail("Bytes", program.size());
		co_return std::vector<uint8_t>();
	}
	co_return program;
}

} // namespace island_authority

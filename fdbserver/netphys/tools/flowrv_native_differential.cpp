/*
 * flowrv_native_differential.cpp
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

// A translated guest (guest_translator, GuestNative.h) against the interpreter.
//
//   instructions ELF ROUNDS      the guest of guest_of_every_instruction: each of its functions is begun ROUNDS times
//                                with random and edge values in every register, and run in slices of random budgets.
//                                After each slice everything of the two machines must be the same. The planted
//                                translations must differ
//   pile|play ELF CUBES TICKS [SLICE]    the physics guest, both ways side by side: the same at each of its steps, its
//   calls
//                                to the host among them
//   interpreted pile|play ELF CUBES TICKS    where the interpreter still runs with the translated guest: a line for
//   each
//                                instruction of the guest, its address and how often
//   speed pile|play interpreted|translated ELF CUBES TICKS    instructions and processor time of a tick, two steps
//
// In `pile` a block of cubes falls and four players throw one each back through it twice a second, with a touch that
// moves nothing keeping all awake. In `play` the cubes rest apart, and four players each carry one for a second across
// the others, throw it and go on to the next, with sleep as the guest has it.

#include "fdbserver/netphys/FlowRV.h"
#include "fdbserver/netphys/Sha256.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <ctime>
#include <fstream>
#include <iterator>
#include <map>
#include <memory>
#include <string>
#include <vector>

using netphys::FlowRV;

namespace netphys::guest_native {
extern FlowRV::NativeGuest const avbd;
extern FlowRV::NativeGuest const instructions;
extern FlowRV::NativeGuest const planted_opcode;
extern FlowRV::NativeGuest const planted_count;
extern FlowRV::NativeGuest const planted_bounds;
} // namespace netphys::guest_native

namespace {

struct Clock final : netphys::IIoDriver {
	uint64_t clock = 0;
	uint64_t now_us() override { return clock += 1000; }
	void entropy_feed(const uint8_t*, size_t) override {}
	void random_fill(uint8_t* r_buffer, size_t p_count) override {
		for (size_t index = 0; index < p_count; index++) {
			r_buffer[index] = (uint8_t)index;
		}
	}
	size_t udp_poll(uint32_t*, uint16_t*, uint8_t*, size_t) override { return 0; }
	void udp_send(uint32_t, uint16_t, const uint8_t*, size_t) override {}
};

uint64_t state = 0x7472616e736c6174ull;
uint64_t random_bits() {
	state += 0x9e3779b97f4a7c15ull;
	uint64_t z = state;
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
	z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
	return z ^ (z >> 31);
}
uint64_t random_below(uint64_t p_below) {
	return (random_bits() >> 8) % p_below;
}

// What of two machines isn't the same, or "".
std::string difference(FlowRV const& p_one, FlowRV const& p_other) {
	for (int index = 0; index < 32; index++) {
		if (p_one.x[index] != p_other.x[index]) {
			return "register x" + std::to_string(index);
		}
		if (p_one.fpr[index] != p_other.fpr[index]) {
			return "register f" + std::to_string(index);
		}
	}
	if (p_one.pc != p_other.pc) {
		return "the place";
	}
	if (p_one.instrs != p_other.instrs) {
		return "the count of instructions";
	}
	if (p_one.fcsr != p_other.fcsr) {
		return "the floating status";
	}
	if (p_one.faulted != p_other.faulted || p_one.exited != p_other.exited || p_one.ecalls != p_other.ecalls ||
	    p_one.reservationValid != p_other.reservationValid || p_one.reservedAddr != p_other.reservedAddr ||
	    p_one.brkCur != p_other.brkCur || p_one.mmapNext != p_other.mmapNext ||
	    p_one.capturedStdout != p_other.capturedStdout) {
		return "the state of the host's calls";
	}
	if (p_one.mem.size() != p_other.mem.size() ||
	    std::memcmp(p_one.mem.data(), p_other.mem.data(), p_one.mem.size()) != 0) {
		return "the memory";
	}
	return "";
}

bool bytes_of(char const* p_path, FlowRV::NativeGuest const& p_guest, std::vector<uint8_t>& r_elf) {
	std::ifstream file(p_path, std::ios::binary);
	r_elf.assign(std::istreambuf_iterator<char>(file), {});
	netphys::Sha256 hash;
	hash.update(r_elf.data(), r_elf.size());
	uint8_t digest[32];
	hash.finish(digest);
	std::string name;
	for (uint8_t byte : digest) {
		name += "0123456789abcdef"[byte >> 4];
		name += "0123456789abcdef"[byte & 15];
	}
	if (name != p_guest.sha256) {
		std::printf("FAIL  %s is not the guest that was translated\n", p_path);
		return false;
	}
	return true;
}

// ---- every instruction ----

constexpr uint64_t DATA = 0x80000;

uint64_t random_float() {
	static uint64_t const EDGES[] = {
		0x0000000000000000, 0x8000000000000000, 0x3ff0000000000000, 0xbff0000000000000, 0x7ff0000000000000,
		0xfff0000000000000, 0x7ff8000000000000, 0xfff8000000000001, 0x7ff0000000000001, 0x0000000000000001,
		0x7fefffffffffffff, 0x000fffffffffffff, 0x41dfffffffc00000, 0x41e0000000000000, 0xc1e0000000200000,
		0x43e0000000000000, 0xc3e0000000000000, 0x43f0000000000000, 0x3fe0000000000000, 0x47efffffefffffff,
	};
	static uint32_t const SINGLE_EDGES[] = { 0x00000000, 0x80000000, 0x3f800000, 0xbf800000, 0x7f800000, 0xff800000,
		                                     0x7fc00000, 0xffc00001, 0x7f800001, 0xff800001, 0x00000001, 0x007fffff,
		                                     0x7f7fffff, 0x4effffff, 0x4f000000, 0xcf000001, 0x5f000000, 0x3f000000 };
	uint64_t drawn = random_bits();
	switch (random_below(10)) {
	case 0:
		return EDGES[random_below(std::size(EDGES))];
	case 1:
		return 0x3ff0000000000000ull + (drawn >> 16) - (drawn << 63);
	case 2:
		return drawn; // not a boxed single, but for a rare one
	case 3:
	case 4:
		return FlowRV::FP_SINGLE_BOX | SINGLE_EDGES[random_below(std::size(SINGLE_EDGES))];
	case 5:
		return FlowRV::FP_SINGLE_BOX | (uint32_t)drawn;
	default:
		return FlowRV::FP_SINGLE_BOX | (0x3f000000u + (uint32_t)(drawn & 0x01ffffff)) |
		       (uint32_t)(drawn >> 32 & 0x80000000u);
	}
}

uint64_t random_integer() {
	static uint64_t const EDGES[] = {
		0, 1, ~0ull, 0x7fffffffffffffff, 0x8000000000000000, 0x7fffffff, 0x80000000, 0xffffffff80000000
	};
	uint64_t drawn = random_bits();
	switch (random_below(4)) {
	case 0:
		return EDGES[random_below(std::size(EDGES))];
	case 1:
		return drawn % 64;
	case 2:
		return (uint64_t)(int64_t)(int32_t)drawn;
	default:
		return drawn;
	}
}

// Rounds that differed, of all.
uint64_t differing(std::vector<uint8_t> const& p_elf,
                   FlowRV::NativeGuest const& p_guest,
                   int p_rounds,
                   bool p_tells,
                   uint64_t& r_native) {
	FlowRV::NativeProgram program(p_guest);
	std::unique_ptr<FlowRV> interpreted = std::make_unique<FlowRV>(), translated = std::make_unique<FlowRV>();
	Clock clocks[2];
	uint64_t different = 0;
	for (FlowRV* machine : { interpreted.get(), translated.get() }) {
		machine->STACK_BYTES = 65536;
		if (!machine->loadElf(p_elf)) {
			return ~0ull;
		}
	}
	translated->native = &program;
	uint64_t base = interpreted->memBase, end = base + interpreted->mem.size();
	std::vector<uint8_t> memory(interpreted->mem.data(), interpreted->mem.data() + interpreted->mem.size());
	for (size_t at = (size_t)(DATA - base); at < memory.size(); at++) {
		memory[at] = (uint8_t)random_bits();
	}
	for (int round = 0; round < p_rounds; round++) {
		for (size_t index = 0; index < p_guest.count; index++) {
			FlowRV& one = *interpreted;
			for (int number = 1; number < 32; number++) {
				one.x[number] = (int64_t)random_integer();
			}
			uint64_t const PLACES[] = { DATA, end - 2048, end - 8, end, base, p_guest.high, DATA + 32768, end - 16 };
			for (int number = 8; number < 16; number++) {
				one.x[number] = (int64_t)(PLACES[random_below(std::size(PLACES))] + random_below(4096) -
				                          (random_below(3) == 0 ? 2048 : 0));
			}
			one.x[2] = (int64_t)(DATA + random_below(65536));
			one.x[17] = (int64_t)(random_below(300));
			for (uint64_t& value : one.fpr) {
				value = random_float();
			}
			one.fcsr = (uint32_t)random_below(random_below(3) == 0 ? 256 : 32);
			one.pc = p_guest.entries[index].address;
			one.instrs = one.ecalls = 0;
			one.faulted = one.exited = one.reservationValid = false;
			one.capturedStdout.clear();
			one.brkBase = one.brkCur = DATA + 65536;
			one.mmapNext = DATA + 70000, one.mmapEnd = end;
			one.roundingSwitched = false;
			std::memcpy(one.mem.data(), memory.data(), memory.size());
			FlowRV& other = *translated;
			std::copy(std::begin(one.x), std::end(one.x), other.x);
			std::copy(std::begin(one.fpr), std::end(one.fpr), other.fpr);
			other.fcsr = one.fcsr, other.pc = one.pc, other.instrs = other.ecalls = 0;
			other.faulted = other.exited = other.reservationValid = false;
			other.reservedAddr = one.reservedAddr;
			other.capturedStdout.clear();
			other.brkBase = other.brkCur = one.brkCur;
			other.mmapNext = one.mmapNext, other.mmapEnd = one.mmapEnd;
			other.roundingSwitched = false;
			std::memcpy(other.mem.data(), memory.data(), memory.size());
			clocks[0].clock = clocks[1].clock = 0;
			for (int slice = 0; slice < 4; slice++) {
				uint64_t budget = random_below(4) == 0 ? 1 + random_below(12) : 20 + random_below(300);
				FlowRV::RunR results[2] = { one.runSlice(clocks[0], budget), other.runSlice(clocks[1], budget) };
				std::string apart = results[0] != results[1] ? "how the slice ended" : difference(one, other);
				if (!apart.empty()) {
					different++;
					if (p_tells && different <= 12) {
						std::printf("  begun at 0x%llx, round %d, slice %d of %llu: %s; now at 0x%llx and 0x%llx after "
						            "%llu and %llu\n",
						            (unsigned long long)p_guest.entries[index].address,
						            round,
						            slice,
						            (unsigned long long)budget,
						            apart.c_str(),
						            (unsigned long long)one.pc,
						            (unsigned long long)other.pc,
						            (unsigned long long)one.instrs,
						            (unsigned long long)other.instrs);
					}
					break;
				}
				if (results[0] != FlowRV::R_BUDGET) {
					break;
				}
			}
			r_native += one.instrs;
		}
	}
	return different;
}

// ---- the physics guest ----

struct Operation {
	uint32_t code = 0, gid = 0;
	double p[7] = {};
};
constexpr uint32_t THROW = 1, RESET = 2, HOLD = 0, PLACE = 5, TOUCH = 6;

struct World {
	FlowRV machine;
	Clock clock;
	std::vector<std::array<uint64_t, 9>> calls; // of the step: each call to the host, its place, count and arguments
	std::vector<uint8_t> out; // what the guest gave at its last step
	std::map<uint64_t, uint64_t>* counts = nullptr; // of what the interpreter runs, by address

	bool step(uint64_t p_slice) { // to the guest's next tick, as FlowRV::runSlice() takes it there
		calls.clear();
		machine.io = &clock;
		uint64_t limit = machine.instrs + p_slice;
		FlowRV::discardHostFlags();
		while (true) {
			if (machine.instrs >= limit) {
				limit = machine.instrs + p_slice;
			}
			if (machine.native != nullptr && machine.runNative(limit)) {
				continue;
			}
			if (counts != nullptr) {
				(*counts)[machine.pc]++;
			}
			FlowRV::StepR result = machine.step();
			if (result == FlowRV::HALT) {
				return false;
			}
			if (result == FlowRV::ECALL) {
				std::array<uint64_t, 9> call = { machine.pc, machine.instrs };
				for (size_t index = 0; index < 7; index++) {
					call[index + 2] = (uint64_t)machine.x[index == 6 ? 17 : 10 + index];
				}
				calls.push_back(call);
				if (machine.serveEcall()) {
					break;
				}
			}
		}
		machine.foldHostFlags();
		out.resize(machine.tickOutLen);
		return machine.readGuest(machine.tickOutPtr, out.data(), out.size()) && out.size() >= 32;
	}
	bool give(std::vector<Operation> const& p_operations) {
		std::vector<uint8_t> in(8 + 64 * p_operations.size());
		uint32_t head[2] = { 0x3149504E, (uint32_t)p_operations.size() };
		std::memcpy(in.data(), head, 8);
		for (size_t index = 0; index < p_operations.size(); index++) {
			std::memcpy(&in[8 + 64 * index], &p_operations[index], 64);
		}
		if (in.size() > machine.tickInCap || !machine.writeGuest(machine.tickInPtr, in.data(), in.size())) {
			return false;
		}
		machine.resumeTick((int64_t)in.size());
		return true;
	}
	void place_of(uint32_t p_gid, double* r_place) const { std::memcpy(r_place, &out[32 + 64 * (p_gid - 1)], 24); }
	uint32_t awake() const { return number(12); }
	uint32_t contacts() const { return number(24); }

private:
	uint32_t number(size_t p_at) const {
		uint32_t value = 0;
		std::memcpy(&value, &out[p_at], 4);
		return value;
	}
};
static_assert(sizeof(Operation) == 64);

constexpr uint64_t SLICE = 600000; // IslandPhysics::SLICE_INSTRUCTIONS_TRANSLATED
constexpr int STEPS_A_THROW = 32, STEPS_A_CARRY = 64, STEPS_A_TURN = 96;

// What the players do before step p_step + 1, from where the cubes are.
std::vector<Operation> operations_at(bool p_piles, uint32_t p_cubes, int p_step, World const& p_world) {
	std::vector<Operation> operations;
	if (p_step == 0 && p_piles) {
		operations.push_back(Operation{ RESET, 0, { (double)p_cubes, 6, 0, 1 } }); // a block, each cube a little turned
		return operations;
	}
	if (p_step == 0) {
		operations.push_back(Operation{ RESET, 0, { (double)p_cubes } });
		uint32_t side = (uint32_t)std::ceil(std::sqrt((double)p_cubes));
		for (uint32_t index = 0; index < p_cubes; index++) {
			double across = ((double)(index % side) - side / 2.0) * 0.4,
			       along = ((double)(index / side) - side / 2.0) * 0.4;
			operations.push_back(Operation{ PLACE, index + 1, { across, 0.1, along, 1, 0, 0, 0 } });
		}
		return operations;
	}
	for (uint32_t player = 0; player < 4; player++) {
		if (p_piles) {
			if (p_step % STEPS_A_THROW == 0) {
				uint32_t gid = 1 + (player * p_cubes / 4 + (uint32_t)(p_step / STEPS_A_THROW) * 5) % p_cubes;
				double place[3];
				p_world.place_of(gid, place);
				double away = std::sqrt(place[0] * place[0] + place[2] * place[2]) + 1e-9;
				operations.push_back(
				    Operation{ THROW, gid, { -place[0] / away * 6, 1.5, -place[2] / away * 6, 0, 3, 1, 2 } });
			}
			continue;
		}
		int turn = p_step + (int)player * 11, within = turn % STEPS_A_TURN;
		uint32_t gid = 1 + (player * p_cubes / 4 + (uint32_t)(turn / STEPS_A_TURN) * 5) % p_cubes;
		double angle = player * 1.5707963267948966 + turn / 64.0;
		if (within < STEPS_A_CARRY) { // a hand on a circle of 1.2 m, at a metre a second or so, just over the others
			operations.push_back(
			    Operation{ HOLD, gid, { 1.2 * std::cos(angle), 0.35, 1.2 * std::sin(angle), 1, 0, 0, 0 } });
		} else if (within == STEPS_A_CARRY) {
			operations.push_back(
			    Operation{ THROW, gid, { -5 * std::cos(angle), 1, -5 * std::sin(angle), 0, 3, 1, 2 } });
		}
	}
	for (uint32_t gid = 1 + (uint32_t)p_step % 16; p_piles && gid <= p_cubes; gid += 16) {
		operations.push_back(Operation{ TOUCH, gid, {} });
	}
	return operations;
}

int side_by_side(std::vector<uint8_t> const& p_elf, bool p_piles, uint32_t p_cubes, int p_ticks, uint64_t p_slice) {
	FlowRV::NativeProgram program(netphys::guest_native::avbd);
	World interpreted, translated;
	translated.machine.native = &program;
	for (World* world : { &interpreted, &translated }) {
		if (!world->machine.loadElf(p_elf)) {
			return 1;
		}
		world->machine.begin(world->clock);
	}
	uint64_t calls = 0;
	for (int step = 0; step <= p_ticks * 2; step++) {
		if (!interpreted.step(~0ull >> 1) || !translated.step(p_slice)) {
			std::printf("FAIL  a world stopped at step %d\n", step);
			return 1;
		}
		calls += interpreted.calls.size();
		std::string apart = interpreted.calls != translated.calls ? "the calls to the host"
		                                                          : difference(interpreted.machine, translated.machine);
		if (!apart.empty()) {
			std::printf("FAIL  step %d: %s differs\n", step, apart.c_str());
			return 1;
		}
		std::vector<Operation> operations = operations_at(p_piles, p_cubes, step, interpreted);
		if (!interpreted.give(operations) || !translated.give(operations)) {
			return 1;
		}
	}
	std::printf("PASS  %s of %u cubes: registers, floating status, place, count, memory and %llu calls are the same at "
	            "each of %d steps, %llu instructions\n",
	            p_piles ? "pile" : "play",
	            p_cubes,
	            (unsigned long long)calls,
	            p_ticks * 2 + 1,
	            (unsigned long long)interpreted.machine.instrs);
	return 0;
}

double processor_seconds() {
	timespec now;
	clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &now);
	return (double)now.tv_sec + (double)now.tv_nsec * 1e-9;
}

template <class T>
T at_share(std::vector<T> p_values, double p_share) {
	std::sort(p_values.begin(), p_values.end());
	return p_values[(size_t)(p_share * (double)(p_values.size() - 1))];
}

// More than this, and translated_functions.txt has fallen behind the guest: it is made again from what this prints.
constexpr double INTERPRETED_MOST = 0.01;

int interpreted_still(std::vector<uint8_t> const& p_elf, bool p_piles, uint32_t p_cubes, int p_ticks) {
	FlowRV::NativeProgram program(netphys::guest_native::avbd);
	World world;
	world.machine.native = &program;
	if (!world.machine.loadElf(p_elf)) {
		return 1;
	}
	world.machine.begin(world.clock);
	std::map<uint64_t, uint64_t> counts;
	uint64_t before = 0, interpreted = 0;
	for (int step = 0; step <= p_ticks * 2; step++) {
		if (!world.step(SLICE) || !world.give(operations_at(p_piles, p_cubes, step, world))) {
			return 1;
		}
		if (step == 1) { // the world is made
			world.counts = &counts;
			before = world.machine.instrs;
		}
	}
	for (std::pair<const uint64_t, uint64_t> const& count : counts) {
		std::printf("%llx %llu\n", (unsigned long long)count.first, (unsigned long long)count.second);
		interpreted += count.second;
	}
	double share = (double)interpreted / (double)(world.machine.instrs - before);
	bool passed = share <= INTERPRETED_MOST;
	std::fprintf(stderr,
	             "%s  %.3f%% of the instructions of %d ticks are interpreted, at most %.1f%% may be\n",
	             passed ? "PASS" : "FAIL",
	             share * 100,
	             p_ticks,
	             INTERPRETED_MOST * 100);
	return passed ? 0 : 1;
}

int speed(std::vector<uint8_t> const& p_elf, bool p_piles, bool p_translated, uint32_t p_cubes, int p_ticks) {
	FlowRV::NativeProgram program(netphys::guest_native::avbd);
	World world;
	world.machine.native = p_translated ? &program : nullptr;
	if (!world.machine.loadElf(p_elf)) {
		return 1;
	}
	world.machine.begin(world.clock);
	std::vector<double> seconds, instructions, contacts, awake;
	double spent = 0, spent_in_all = 0;
	uint64_t before = 0, counted = 0;
	for (int step = 0; step <= p_ticks * 2; step++) {
		double began = processor_seconds();
		if (!world.step(SLICE)) {
			return 1;
		}
		spent += processor_seconds() - began;
		if (step % 2 == 0) {
			if (step > 32) {
				seconds.push_back(spent * 1e3);
				instructions.push_back((double)(world.machine.instrs - before) / 1e6);
				contacts.push_back(world.contacts());
				awake.push_back(world.awake());
				spent_in_all += spent;
				counted += world.machine.instrs - before;
			}
			before = world.machine.instrs;
			spent = 0;
		}
		if (!world.give(operations_at(p_piles, p_cubes, step, world))) {
			return 1;
		}
	}
	double load[1] = { 0 };
	getloadavg(load, 1);
	std::printf(
	    "%s of %u cubes, %s, %zu ticks: awake median %.0f, contacts median %.0f most %.0f; M instructions a tick "
	    "mean %.2f p95 %.2f p99 %.2f; processor ms a tick median %.2f p95 %.2f p99 %.2f most %.2f; "
	    "%.0f M instructions a processor second; load %.1f\n",
	    p_piles ? "pile" : "play",
	    p_cubes,
	    p_translated ? "translated" : "interpreted",
	    seconds.size(),
	    at_share(awake, 0.5),
	    at_share(contacts, 0.5),
	    at_share(contacts, 1),
	    (double)counted / 1e6 / (double)seconds.size(),
	    at_share(instructions, 0.95),
	    at_share(instructions, 0.99),
	    at_share(seconds, 0.5),
	    at_share(seconds, 0.95),
	    at_share(seconds, 0.99),
	    at_share(seconds, 1),
	    (double)counted / 1e6 / spent_in_all,
	    load[0]);
	return 0;
}

} // namespace

int main(int p_count, char** p_arguments) {
	std::string mode = p_count > 1 ? p_arguments[1] : "";
	std::vector<uint8_t> elf;
	if (mode == "instructions" && p_count == 4) {
		if (!bytes_of(p_arguments[2], netphys::guest_native::instructions, elf)) {
			return 1;
		}
		int rounds = std::atoi(p_arguments[3]);
		uint64_t ran = 0, ignored = 0;
		uint64_t different = differing(elf, netphys::guest_native::instructions, rounds, true, ran);
		bool passed = different == 0 && ran > 0;
		std::printf("%s  %llu of %zu places begun %d times differ, over %llu instructions\n",
		            passed ? "PASS" : "FAIL",
		            (unsigned long long)different,
		            netphys::guest_native::instructions.count,
		            rounds,
		            (unsigned long long)ran);
		std::pair<char const*, FlowRV::NativeGuest const*> const PLANTED[] = {
			{ "a wrong operation", &netphys::guest_native::planted_opcode },
			{ "a block that counts one too few", &netphys::guest_native::planted_count },
			{ "a load that isn't checked", &netphys::guest_native::planted_bounds },
		};
		for (std::pair<char const*, FlowRV::NativeGuest const*> const& planted : PLANTED) {
			uint64_t seen = differing(elf, *planted.second, rounds, false, ignored);
			std::printf("%s  planted: %s is seen %llu times\n",
			            seen > 0 ? "PASS" : "FAIL",
			            planted.first,
			            (unsigned long long)seen);
			passed = passed && seen > 0;
		}
		std::printf("flowrv_native_differential instructions: %s\n", passed ? "PASS" : "FAIL");
		return passed ? 0 : 1;
	}
	if ((mode == "pile" || mode == "play") && (p_count == 5 || p_count == 6) &&
	    bytes_of(p_arguments[2], netphys::guest_native::avbd, elf)) {
		return side_by_side(elf,
		                    mode == "pile",
		                    (uint32_t)std::atoi(p_arguments[3]),
		                    std::atoi(p_arguments[4]),
		                    p_count == 6 ? std::strtoull(p_arguments[5], nullptr, 10) : SLICE);
	}
	if (mode == "interpreted" && p_count == 6 && bytes_of(p_arguments[3], netphys::guest_native::avbd, elf)) {
		return interpreted_still(
		    elf, std::string(p_arguments[2]) == "pile", (uint32_t)std::atoi(p_arguments[4]), std::atoi(p_arguments[5]));
	}
	if (mode == "speed" && p_count == 7 && bytes_of(p_arguments[4], netphys::guest_native::avbd, elf)) {
		return speed(elf,
		             std::string(p_arguments[2]) == "pile",
		             std::string(p_arguments[3]) == "translated",
		             (uint32_t)std::atoi(p_arguments[5]),
		             std::atoi(p_arguments[6]));
	}
	std::fprintf(stderr,
	             "flowrv_native_differential instructions ELF ROUNDS | pile|play ELF CUBES TICKS | interpreted "
	             "pile|play ELF CUBES TICKS | speed pile|play interpreted|translated ELF CUBES TICKS\n");
	return 2;
}

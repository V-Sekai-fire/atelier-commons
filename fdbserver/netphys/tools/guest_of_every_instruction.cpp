/*
 * guest_of_every_instruction.cpp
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

// guest_of_every_instruction ELF FUNCTIONS
//
// Writes a guest of random functions for flowrv_native_differential, and their names for guest_translator. Together
// they hold every instruction FlowRV runs, with random registers and immediates: compressed parcels of any bits,
// branches and jumps within a function and out of it, and encodings that trap. The same guest each time.

#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

namespace {

constexpr uint64_t CODE = 0x10000, DATA = 0x80000;
constexpr int FUNCTIONS = 600, INSTRUCTIONS = 24;

uint64_t state = 0x6e61746976650a01ull;
uint32_t random_below(uint32_t p_below) {
	state += 0x9e3779b97f4a7c15ull;
	uint64_t z = state;
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
	z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
	return (uint32_t)((z ^ (z >> 31)) >> 16) % p_below;
}

uint32_t random_register() {
	return random_below(32);
}
// Registers 8 to 15 hold addresses when a function is begun, and a compressed instruction names no others.
uint32_t address_register() {
	return random_below(8) + 8;
}
// Few of them, so that what one instruction writes the next ones read.
uint32_t float_register() {
	return random_below(8) + 8;
}
uint32_t rounding() {
	uint32_t drawn = random_below(20);
	return drawn < 14 ? 7 : drawn < 16 ? 0 : drawn - 15;
}

uint32_t of_fields(uint32_t f7, uint32_t rs2, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t op) {
	return f7 << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | rd << 7 | op;
}
// Between any two registers, over p_offset bytes.
uint32_t branch(int32_t p_offset) {
	uint32_t o = (uint32_t)p_offset, f3 = random_below(8);
	return (o >> 12 & 1) << 31 | (o >> 5 & 63) << 25 | random_register() << 20 | random_register() << 15 | f3 << 12 |
	       (o >> 1 & 15) << 8 | (o >> 11 & 1) << 7 | 0x63;
}

uint32_t float_instruction() {
	uint32_t format = random_below(2), rd = float_register(), one = float_register(), other = float_register();
	switch (random_below(16)) {
	case 0:
	case 1:
	case 2:
		return of_fields(random_below(4) << 2 | format, other, one, rounding(), rd, 0x53); // add to divide
	case 3:
		return of_fields(0x0b << 2 | format, 0, one, rounding(), rd, 0x53); // square root
	case 4:
		return of_fields(
		    0x04 << 2 | format, random_below(3) == 0 ? one : other, one, random_below(4), rd, 0x53); // signs
	case 5:
		return of_fields(0x05 << 2 | format, other, one, random_below(3), rd, 0x53); // minimum, maximum
	case 6:
		return of_fields(0x08 << 2 | format, 1 - format, one, rounding(), rd, 0x53); // one width to the other
	case 7:
	case 8:
		return of_fields(0x14 << 2 | format, other, one, random_below(4), random_register(), 0x53); // comparisons
	case 9:
		return of_fields(
		    0x18 << 2 | format, random_below(4), one, random_below(3) == 0 ? rounding() : 1, random_register(), 0x53);
	case 10:
		return of_fields(0x1a << 2 | format, random_below(4), random_register(), rounding(), rd, 0x53);
	case 11:
		return of_fields(0x1c << 2 | format, 0, one, random_below(2), random_register(), 0x53); // bits, class
	case 12:
		return of_fields(0x1e << 2 | format, 0, random_register(), 0, rd, 0x53);
	default:
		return float_register() << 27 | format << 25 | other << 20 | one << 15 | rounding() << 12 | rd << 7 |
		       (0x43 + 4 * random_below(4)); // the fused ones
	}
}

uint32_t instruction(int p_place) {
	uint32_t rd = random_register(), one = random_register(), other = random_register(), f3 = random_below(8);
	switch (random_below(24)) {
	case 0:
		return random_below(1u << 20) << 12 | rd << 7 | (random_below(2) == 0 ? 0x37 : 0x17);
	case 1:
	case 2:
		return of_fields(random_below(128), other, one, f3, rd, 0x13);
	case 3:
		return of_fields(random_below(2) << 5, other, one, f3, rd, 0x1b);
	case 4:
	case 5:
		return of_fields(random_below(3) == 0 ? 0x20 : random_below(2), other, one, f3, rd, 0x33);
	case 6:
	case 7:
		return of_fields(random_below(3) == 0 ? 0x20 : random_below(2), other, one, f3, rd, 0x3b);
	case 8:
	case 9:
		return of_fields(random_below(128), other, address_register(), f3, rd, 0x03);
	case 10:
		return of_fields(random_below(128), other, address_register(), random_below(5), rd, 0x23);
	case 11:
		return of_fields(random_below(128), other, address_register(), 2 + random_below(2), float_register(), 0x07);
	case 12:
		return of_fields(random_below(128), float_register(), address_register(), 2 + random_below(2), rd, 0x27);
	case 13:
		return branch(((int32_t)random_below(INSTRUCTIONS) - p_place) * 4);
	case 14: {
		uint32_t offset = (uint32_t)(((int32_t)random_below(INSTRUCTIONS + 4) - p_place) * 4);
		return (offset >> 20 & 1) << 31 | (offset >> 1 & 0x3ff) << 21 | (offset >> 11 & 1) << 20 |
		       (offset >> 12 & 0xff) << 12 | (random_below(2) == 0 ? 0 : rd) << 7 | 0x6f;
	}
	case 15:
		switch (random_below(6)) {
		case 0:
			return of_fields(random_below(128), other, one, 0, rd, 0x67);
		case 1:
			return of_fields(
			    random_below(32) << 2, other, address_register(), 2 + random_below(2), rd, 0x2f); // atomics
		case 2:
			return of_fields(0, 1 + random_below(3), one, f3 == 0 ? 1 : f3, rd, 0x73); // the floating status
		case 3:
			return of_fields(0, 0, 0, random_below(3), 0, 0x0f);
		default:
			return float_instruction();
		}
	default:
		return float_instruction();
	}
}

void number(std::vector<uint8_t>& r_bytes, uint64_t p_value, int p_count) {
	for (int index = 0; index < p_count; index++) {
		r_bytes.push_back((uint8_t)(p_value >> (8 * index)));
	}
}

} // namespace

int main(int p_count, char** p_arguments) {
	if (p_count < 3) {
		return 2;
	}
	std::vector<uint8_t> code, symbols(24, 0), names(1, 0);
	std::string listed;
	for (int function = 0; function < FUNCTIONS; function++) {
		uint64_t begin = code.size();
		for (int place = 0; place < INSTRUCTIONS; place++) {
			if (random_below(4) == 0) { // two compressed ones, so that a branch of whole words goes to an instruction
				for (int half = 0; half < 2; half++) {
					uint32_t parcel = random_below(1u << 16);
					number(code, (parcel & 3) == 3 ? parcel & ~1u : parcel, 2);
				}
			} else {
				number(code, instruction(place), 4);
			}
		}
		number(code, 0x00008067, 4); // return
		std::string name = "random_" + std::to_string(function);
		number(symbols, names.size(), 4);
		number(symbols, 0x12, 4); // a global function
		number(symbols, CODE + begin, 8);
		number(symbols, code.size() - begin, 8);
		names.insert(names.end(), name.begin(), name.end());
		names.push_back(0);
		listed += name + "\n";
	}
	constexpr uint64_t HEADERS = 64 + 2 * 56 + 3 * 64;
	std::vector<uint8_t> elf = { 0x7f, 'E', 'L', 'F', 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
	number(elf, 2, 2), number(elf, 243, 2), number(elf, 1, 4), number(elf, CODE, 8);
	number(elf, 64, 8), number(elf, 64 + 2 * 56, 8), number(elf, 5, 4), number(elf, 64, 2);
	number(elf, 56, 2), number(elf, 2, 2), number(elf, 64, 2), number(elf, 3, 2), number(elf, 0, 2);
	number(elf, 1, 4), number(elf, 5, 4), number(elf, HEADERS, 8), number(elf, CODE, 8), number(elf, CODE, 8);
	number(elf, code.size(), 8), number(elf, code.size(), 8), number(elf, 4096, 8);
	number(elf, 1, 4), number(elf, 6, 4), number(elf, 0, 8), number(elf, DATA, 8), number(elf, DATA, 8);
	number(elf, 0, 8), number(elf, 65536, 8), number(elf, 4096, 8);
	elf.resize(elf.size() + 64, 0);
	number(elf, 0, 4), number(elf, 2, 4), number(elf, 0, 8), number(elf, 0, 8), number(elf, HEADERS + code.size(), 8);
	number(elf, symbols.size(), 8), number(elf, 2, 4), number(elf, 1, 4), number(elf, 8, 8), number(elf, 24, 8);
	number(elf, 0, 4), number(elf, 3, 4), number(elf, 0, 8), number(elf, 0, 8);
	number(elf, HEADERS + code.size() + symbols.size(), 8), number(elf, names.size(), 8), number(elf, 0, 8);
	number(elf, 1, 8), number(elf, 0, 8);
	for (std::vector<uint8_t> const* part : { &code, &symbols, &names }) {
		elf.insert(elf.end(), part->begin(), part->end());
	}
	FILE* file = std::fopen(p_arguments[1], "wb");
	FILE* list = std::fopen(p_arguments[2], "wb");
	if (file == nullptr || list == nullptr) {
		return 1;
	}
	std::fwrite(elf.data(), 1, elf.size(), file);
	std::fwrite(listed.data(), 1, listed.size(), list);
	return std::fclose(file) + std::fclose(list) == 0 ? 0 : 1;
}

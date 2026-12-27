/*
 * guest_translator.cpp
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

// guest_translator GUEST_ELF FUNCTIONS NAME DIRECTORY PARTS [PLANT]
//
// Writes the functions of a guest named in FUNCTIONS (a symbol a line) as C++, the guest NAME, over GuestNative.h,
// which netphys::FlowRV runs in the interpreter's place. What it writes depends on the two files and the names alone.
//
// DIRECTORY/NAME.cpp has the table of them and DIRECTORY/NAME_1.cpp to NAME_<PARTS>.cpp the functions, shared out by
// size so that they can be compiled side by side.
//
// Each guest function becomes one C++ function with the guest's registers in local variables. A single in a floating
// register is kept unboxed, as a float, where every path to an instruction leaves one there. PLANT writes a defect that
// flowrv_native_differential has to see: `opcode` (a subtraction for an addition), `count` (a block that counts one
// instruction too few) or `bounds` (loads that are not checked).

#include "fdbserver/netphys/Sha256.h"

#include <algorithm>
#include <cstdint>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iterator>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace {

std::string plant;

std::string text(char const* p_format, ...) __attribute__((format(printf, 1, 2)));
std::string text(char const* p_format, ...) {
	char buffer[2048];
	va_list arguments;
	va_start(arguments, p_format);
	std::vsnprintf(buffer, sizeof buffer, p_format, arguments);
	va_end(arguments);
	return buffer;
}

struct Elf {
	std::vector<uint8_t> bytes;
	uint64_t text_low = ~0ull, text_high = 0; // the executable segment
	struct Segment {
		uint64_t offset, address, file_size;
	};
	std::vector<Segment> segments;
	std::map<std::string, std::vector<std::pair<uint64_t, uint64_t>>> functions; // by name: address and size

	uint64_t number(uint64_t p_offset, int p_bytes) const {
		uint64_t value = 0;
		for (int index = 0; index < p_bytes && p_offset + (uint64_t)index < bytes.size(); index++) {
			value |= (uint64_t)bytes[p_offset + (uint64_t)index] << (8 * index);
		}
		return value;
	}
	uint32_t code(uint64_t p_address, int p_bytes) const {
		for (Segment const& segment : segments) {
			if (p_address >= segment.address && p_address - segment.address + (uint64_t)p_bytes <= segment.file_size) {
				return (uint32_t)number(segment.offset + (p_address - segment.address), p_bytes);
			}
		}
		return 0;
	}
	bool read(char const* p_path) {
		std::ifstream file(p_path, std::ios::binary);
		bytes.assign(std::istreambuf_iterator<char>(file), {});
		if (bytes.size() < 64 || number(0, 4) != 0x464c457f || bytes[4] != 2) {
			return false;
		}
		uint64_t programs = number(32, 8), sections = number(40, 8);
		for (uint64_t index = 0; index < number(56, 2); index++) {
			uint64_t at = programs + index * number(54, 2);
			if (number(at, 4) != 1) {
				continue;
			}
			segments.push_back({ number(at + 8, 8), number(at + 16, 8), number(at + 32, 8) });
			if ((number(at + 4, 4) & 1) != 0) {
				text_low = std::min(text_low, number(at + 16, 8));
				text_high = std::max(text_high, number(at + 16, 8) + number(at + 40, 8));
			}
		}
		for (uint64_t index = 0; index < number(60, 2); index++) {
			uint64_t at = sections + index * number(58, 2);
			if (number(at + 4, 4) != 2) { // SHT_SYMTAB
				continue;
			}
			uint64_t names = number(sections + number(at + 40, 4) * number(58, 2) + 24, 8);
			for (uint64_t symbol = number(at + 24, 8); symbol < number(at + 24, 8) + number(at + 32, 8); symbol += 24) {
				uint64_t name = names + number(symbol, 4), size = number(symbol + 16, 8);
				if ((bytes[symbol + 4] & 15) != 2 || size == 0 || name >= bytes.size()) { // STT_FUNC
					continue;
				}
				functions[(char const*)&bytes[name]].push_back({ number(symbol + 8, 8), size });
			}
		}
		return text_high > text_low;
	}
};

// ---- compressed instructions as the ones they stand for; 0 for what has no translation ----

uint32_t encode_register(uint32_t f7, uint32_t rs2, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t op) {
	return f7 << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | rd << 7 | op;
}
uint32_t encode_immediate(int32_t imm, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t op) {
	return (uint32_t)imm << 20 | rs1 << 15 | f3 << 12 | rd << 7 | op;
}
uint32_t encode_store(uint32_t imm, uint32_t rs2, uint32_t rs1, uint32_t f3, uint32_t op) {
	return (imm >> 5 & 0x7f) << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | (imm & 0x1f) << 7 | op;
}
uint32_t encode_branch(int32_t offset, uint32_t rs1, uint32_t f3) {
	uint32_t o = (uint32_t)offset;
	return (o >> 12 & 1) << 31 | (o >> 5 & 0x3f) << 25 | rs1 << 15 | f3 << 12 | (o >> 1 & 0xf) << 8 |
	       (o >> 11 & 1) << 7 | 0x63;
}
uint32_t encode_jump(int32_t offset, uint32_t rd) {
	uint32_t o = (uint32_t)offset;
	return (o >> 20 & 1) << 31 | (o >> 1 & 0x3ff) << 21 | (o >> 11 & 1) << 20 | (o >> 12 & 0xff) << 12 | rd << 7 | 0x6f;
}
int32_t extended(uint32_t p_value, int p_bits) {
	return (int32_t)(p_value << (32 - p_bits)) >> (32 - p_bits);
}

uint32_t expanded(uint32_t c) {
	uint32_t f3 = c >> 13 & 7, full = c >> 7 & 31, other = c >> 2 & 31, high = (c >> 7 & 7) + 8, low = (c >> 2 & 7) + 8;
	uint32_t shift = (c >> 12 & 1) << 5 | (c >> 2 & 31);
	int32_t six = extended(shift, 6);
	uint32_t doubles = (c >> 10 & 7) << 3 | (c >> 5 & 3) << 6;
	uint32_t words = (c >> 10 & 7) << 3 | (c >> 6 & 1) << 2 | (c >> 5 & 1) << 6;
	switch ((c & 3) << 3 | f3) {
	case 0: {
		uint32_t imm = (c >> 11 & 3) << 4 | (c >> 7 & 15) << 6 | (c >> 6 & 1) << 2 | (c >> 5 & 1) << 3;
		return imm == 0 ? 0 : encode_immediate((int32_t)imm, 2, 0, low, 0x13);
	}
	case 1:
		return encode_immediate((int32_t)doubles, high, 3, low, 0x07);
	case 2:
		return encode_immediate((int32_t)words, high, 2, low, 0x03);
	case 3:
		return encode_immediate((int32_t)doubles, high, 3, low, 0x03);
	case 5:
		return encode_store(doubles, low, high, 3, 0x27);
	case 6:
		return encode_store(words, low, high, 2, 0x23);
	case 7:
		return encode_store(doubles, low, high, 3, 0x23);
	case 8:
		return encode_immediate(six, full, 0, full, 0x13);
	case 9:
		return encode_immediate(six, full, 0, full, 0x1b);
	case 10:
		return encode_immediate(six, 0, 0, full, 0x13);
	case 11:
		if (full == 2) {
			return encode_immediate(extended((c >> 12 & 1) << 9 | (c >> 6 & 1) << 4 | (c >> 5 & 1) << 6 |
			                                     (c >> 3 & 3) << 7 | (c >> 2 & 1) << 5,
			                                 10),
			                        2,
			                        0,
			                        2,
			                        0x13);
		}
		return (uint32_t)six << 12 | full << 7 | 0x37;
	case 12:
		switch (c >> 10 & 3) {
		case 0:
			return encode_immediate((int32_t)shift, high, 5, high, 0x13);
		case 1:
			return encode_immediate((int32_t)(shift | 0x400), high, 5, high, 0x13);
		case 2:
			return encode_immediate(six, high, 7, high, 0x13);
		}
		switch ((c >> 12 & 1) << 2 | (c >> 5 & 3)) {
		case 0:
			return encode_register(0x20, low, high, 0, high, 0x33);
		case 1:
			return encode_register(0, low, high, 4, high, 0x33);
		case 2:
			return encode_register(0, low, high, 6, high, 0x33);
		case 3:
			return encode_register(0, low, high, 7, high, 0x33);
		case 4:
			return encode_register(0x20, low, high, 0, high, 0x3b);
		case 5:
			return encode_register(0, low, high, 0, high, 0x3b);
		}
		return 0;
	case 13:
		return encode_jump(extended((c >> 12 & 1) << 11 | (c >> 8 & 1) << 10 | (c >> 9 & 3) << 8 | (c >> 6 & 1) << 7 |
		                                (c >> 7 & 1) << 6 | (c >> 2 & 1) << 5 | (c >> 11 & 1) << 4 | (c >> 3 & 7) << 1,
		                            12),
		                   0);
	case 14:
	case 15:
		return encode_branch(extended((c >> 12 & 1) << 8 | (c >> 10 & 3) << 3 | (c >> 5 & 3) << 6 | (c >> 3 & 3) << 1 |
		                                  (c >> 2 & 1) << 5,
		                              9),
		                     high,
		                     f3 & 1);
	case 16:
		return encode_immediate((int32_t)shift, full, 1, full, 0x13);
	case 17:
		return encode_immediate(
		    (int32_t)((c >> 12 & 1) << 5 | (c >> 5 & 3) << 3 | (c >> 2 & 7) << 6), 2, 3, full, 0x07);
	case 18:
		return full == 0 ? 0
		                 : encode_immediate(
		                       (int32_t)((c >> 12 & 1) << 5 | (c >> 4 & 7) << 2 | (c >> 2 & 3) << 6), 2, 2, full, 0x03);
	case 19:
		return full == 0 ? 0
		                 : encode_immediate(
		                       (int32_t)((c >> 12 & 1) << 5 | (c >> 5 & 3) << 3 | (c >> 2 & 7) << 6), 2, 3, full, 0x03);
	case 20:
		if (other == 0) {
			return full == 0 ? 0 : encode_immediate(0, full, 0, c >> 12 & 1, 0x67);
		}
		return encode_register(0, other, (c >> 12 & 1) != 0 ? full : 0, 0, full, 0x33);
	case 21:
		return encode_store((c >> 10 & 7) << 3 | (c >> 7 & 7) << 6, other, 2, 3, 0x27);
	case 22:
		return encode_store((c >> 9 & 15) << 2 | (c >> 7 & 3) << 6, other, 2, 2, 0x23);
	case 23:
		return encode_store((c >> 10 & 7) << 3 | (c >> 7 & 7) << 6, other, 2, 3, 0x23);
	}
	return 0;
}

// ---- one instruction ----

enum class Kind { none, plain, load, store, branch, jump, jump_register };
enum class Read { none, single, twofold, raw };

struct Instruction {
	uint64_t address = 0;
	int length = 4;
	uint32_t raw = 0;
	Kind kind = Kind::none;
	uint32_t op = 0, rd = 0, f3 = 0, rs1 = 0, rs2 = 0, rs3 = 0, f7 = 0;
	int64_t immediate = 0;
	// The floating registers it reads, and whether it writes rd among them.
	Read reads[3] = { Read::none, Read::none, Read::none };
	bool writes_float = false;

	uint32_t source(int p_index) const { return p_index == 0 ? rs1 : p_index == 1 ? rs2 : rs3; }
	uint64_t target() const { return address + (uint64_t)immediate; }
	uint64_t next() const { return address + (uint64_t)length; }
};

bool nearest(uint32_t p_rounding) {
	return p_rounding == 0 || p_rounding == 4 || p_rounding >= 5; // as FlowRV::hostRoundingMode() reads the field
}

Instruction decoded(Elf const& p_elf, uint64_t p_address) {
	Instruction one;
	one.address = p_address;
	uint32_t raw = p_elf.code(p_address, 2);
	if ((raw & 3) != 3) {
		one.length = 2;
		raw = raw == 0 ? 0 : expanded(raw);
	} else {
		raw = p_elf.code(p_address, 4);
	}
	one.raw = raw;
	if (raw == 0) {
		return one;
	}
	one.op = raw & 127, one.rd = raw >> 7 & 31, one.f3 = raw >> 12 & 7;
	one.rs1 = raw >> 15 & 31, one.rs2 = raw >> 20 & 31, one.rs3 = raw >> 27, one.f7 = raw >> 25;
	one.immediate = (int32_t)raw >> 20;
	Read width = (one.f7 & 3) == 1 ? Read::twofold : Read::single;
	switch (one.op) {
	case 0x37:
	case 0x17:
		one.immediate = (int32_t)(raw & 0xfffff000);
		one.kind = Kind::plain;
		break;
	case 0x6f:
		one.immediate =
		    extended((raw >> 31) << 20 | (raw >> 12 & 255) << 12 | (raw >> 20 & 1) << 11 | (raw >> 21 & 1023) << 1, 21);
		one.kind = Kind::jump;
		break;
	case 0x67:
		one.kind = Kind::jump_register;
		break;
	case 0x63:
		one.immediate =
		    extended((raw >> 31) << 12 | (raw >> 7 & 1) << 11 | (raw >> 25 & 63) << 5 | (raw >> 8 & 15) << 1, 13);
		one.kind = one.f3 == 2 || one.f3 == 3 ? Kind::none : Kind::branch;
		break;
	case 0x03:
		one.kind = one.f3 == 7 ? Kind::none : Kind::load;
		break;
	case 0x23:
		one.immediate = extended((raw >> 25) << 5 | (raw >> 7 & 31), 12);
		one.kind = one.f3 > 3 ? Kind::none : Kind::store;
		break;
	case 0x07:
		one.kind = one.f3 == 2 || one.f3 == 3 ? Kind::load : Kind::none;
		one.writes_float = true;
		break;
	case 0x27:
		one.immediate = extended((raw >> 25) << 5 | (raw >> 7 & 31), 12);
		one.kind = one.f3 == 2 || one.f3 == 3 ? Kind::store : Kind::none;
		one.reads[1] = one.f3 == 2 ? Read::single : Read::raw;
		break;
	case 0x13:
	case 0x0f:
		one.kind = one.op == 0x0f && one.f3 > 1 ? Kind::none : Kind::plain;
		break;
	case 0x1b:
		one.kind = one.f3 == 0 || one.f3 == 1 || one.f3 == 5 ? Kind::plain : Kind::none;
		break;
	case 0x33:
		one.kind =
		    one.f7 == 0 || one.f7 == 1 || (one.f7 == 0x20 && (one.f3 == 0 || one.f3 == 5)) ? Kind::plain : Kind::none;
		break;
	case 0x3b:
		if (one.f7 == 1) {
			one.kind = one.f3 == 0 || one.f3 >= 4 ? Kind::plain : Kind::none;
		} else if (one.f7 == 0 || one.f7 == 0x20) {
			one.kind = one.f3 == 0 || one.f3 == 5 || (one.f3 == 1 && one.f7 == 0) ? Kind::plain : Kind::none;
		}
		break;
	case 0x43:
	case 0x47:
	case 0x4b:
	case 0x4f:
		one.kind = nearest(one.f3) && (one.f7 & 3) < 2 ? Kind::plain : Kind::none;
		one.reads[0] = one.reads[1] = one.reads[2] = width;
		one.writes_float = true;
		break;
	case 0x53: {
		uint32_t function = one.f7 >> 2;
		if ((one.f7 & 3) > 1) {
			break;
		}
		one.kind = Kind::plain;
		one.writes_float = true;
		switch (function) {
		case 0:
		case 1:
		case 2:
		case 3:
			one.reads[0] = one.reads[1] = width;
			one.kind = nearest(one.f3) ? Kind::plain : Kind::none;
			break;
		case 0x0b:
			one.reads[0] = width;
			one.kind = nearest(one.f3) ? Kind::plain : Kind::none;
			break;
		case 0x04:
			one.reads[0] = one.reads[1] = width == Read::twofold ? Read::raw : width;
			one.kind = one.f3 < 3 ? Kind::plain : Kind::none;
			break;
		case 0x05:
			one.reads[0] = one.reads[1] = width;
			one.kind = one.f3 < 2 ? Kind::plain : Kind::none;
			break;
		case 0x08:
			one.reads[0] = width == Read::twofold ? Read::single : Read::twofold;
			one.kind = nearest(one.f3) ? Kind::plain : Kind::none;
			break;
		case 0x14:
			one.reads[0] = one.reads[1] = width;
			one.writes_float = false;
			one.kind = one.f3 < 3 ? Kind::plain : Kind::none;
			break;
		case 0x18:
			one.reads[0] = width;
			one.writes_float = false;
			break;
		case 0x1a:
			one.kind = nearest(one.f3) ? Kind::plain : Kind::none;
			break;
		case 0x1c:
			one.reads[0] = Read::raw;
			one.writes_float = false;
			one.kind = one.f3 == 0 ? Kind::plain : Kind::none;
			break;
		case 0x1e:
			break;
		default:
			one.kind = Kind::none;
		}
		break;
	}
	default:
		break;
	}
	if (one.kind == Kind::none) {
		one.reads[0] = one.reads[1] = one.reads[2] = Read::none;
		one.writes_float = false;
	}
	return one;
}

// ---- one function ----

// What the variable of a floating register holds. A single is in s, unboxed; all else is in d, as the register has it.
// After an operation it may be a NaN of the host's: the register's value is then the canonical one.
enum class Holds { nothing_yet, single_of_operation, single, twofold_of_operation, twofold };
using Registers = std::vector<Holds>;

bool is_single(Holds p_holds) {
	return p_holds == Holds::single || p_holds == Holds::single_of_operation;
}
Holds meet(Holds p_one, Holds p_other) {
	if (p_one == p_other || p_other == Holds::nothing_yet) {
		return p_one;
	}
	if (p_one == Holds::nothing_yet) {
		return p_other;
	}
	return is_single(p_one) && is_single(p_other) ? Holds::single : Holds::twofold;
}

struct Function {
	std::string name;
	uint64_t begin = 0, end = 0;
	std::vector<Instruction> code;
	std::map<uint64_t, size_t> at; // address to place in code
	// Accesses that are made whatever happens between here and the last of them, so they are checked at once here: from
	// `least` to before `end` at an address register that nothing writes meanwhile.
	struct Check {
		size_t place = 0; // in the block
		struct Range {
			int64_t least = 0, end = 0;
			bool stores = false;
			void add(int64_t p_least, int64_t p_end, bool p_stores) {
				bool first = end == least;
				least = first ? p_least : std::min(least, p_least);
				end = first ? p_end : std::max(end, p_end);
				stores = stores || p_stores;
			}
		};
		std::map<uint32_t, Range> registers;
	};
	struct Block {
		size_t first = 0, count = 0;
		std::vector<uint64_t> next; // the blocks of this function that can follow
		bool entry = false, loop = false;
		uint64_t most = 0; // instructions before the next place it can stop
		Registers in;
		std::vector<bool> wants_single = std::vector<bool>(32, false);
		bool stack_checked = true; // however it is come to, the stack register's accesses of the function are inside
		std::vector<Check> checks;
	};
	std::map<uint64_t, Block> blocks;
	std::map<uint64_t, uint32_t> entries;
	uint32_t integers = 0, floats = 0; // the registers it names

	Function(Elf const& p_elf, std::string p_name, uint64_t p_begin, uint64_t p_size)
	  : name(std::move(p_name)), begin(p_begin), end(p_begin + p_size) {
		for (uint64_t address = begin; address < end; address += (uint64_t)code.back().length) {
			at[address] = code.size();
			code.push_back(decoded(p_elf, address));
		}
		find_blocks();
		find_loops();
		find_floats();
		find_checks();
	}
	bool within(uint64_t p_address) const { return at.count(p_address) != 0; }

	void find_blocks() {
		std::set<uint64_t> leaders{ begin }, entered{ begin };
		for (Instruction const& one : code) {
			if (one.kind == Kind::branch || one.kind == Kind::jump) {
				if (within(one.target())) {
					leaders.insert(one.target());
				}
			}
			bool ends = one.kind == Kind::none || one.kind == Kind::branch || one.kind == Kind::jump ||
			            one.kind == Kind::jump_register;
			if (ends && within(one.next())) {
				leaders.insert(one.next());
				if (one.kind == Kind::none || (one.kind != Kind::branch && one.rd != 0)) {
					entered.insert(one.next()); // where the interpreter or a call comes back
				}
			}
		}
		for (uint64_t leader : leaders) {
			Block& block = blocks[leader];
			block.first = at[leader];
			block.entry = entered.count(leader) != 0;
			std::set<uint64_t>::iterator following = leaders.upper_bound(leader);
			size_t limit = following == leaders.end() ? code.size() : at[*following];
			block.count = limit - block.first;
			Instruction const& last = code[limit - 1];
			bool falls = last.kind == Kind::branch || last.kind == Kind::plain || last.kind == Kind::load ||
			             last.kind == Kind::store;
			if (falls && within(last.next())) {
				block.next.push_back(last.next());
			}
			if ((last.kind == Kind::branch || (last.kind == Kind::jump && last.rd == 0)) && within(last.target())) {
				block.next.push_back(last.target());
			}
		}
	}

	// A loop is stopped at where it is entered, so that nothing between two such places is without an end.
	void find_loops() {
		std::map<uint64_t, int> visited; // 1 while open, 2 when done
		std::vector<uint64_t> done;
		for (std::pair<const uint64_t, Block>& root : blocks) {
			if (visited[root.first] != 0) {
				continue;
			}
			std::vector<std::pair<uint64_t, size_t>> open{ { root.first, 0 } };
			visited[root.first] = 1;
			while (!open.empty()) {
				uint64_t here = open.back().first;
				if (open.back().second == blocks[here].next.size()) {
					visited[here] = 2;
					done.push_back(here);
					open.pop_back();
					continue;
				}
				uint64_t next = blocks[here].next[open.back().second++];
				if (visited[next] == 1) {
					blocks[next].loop = blocks[next].entry = true;
				} else if (visited[next] == 0) {
					visited[next] = 1;
					open.push_back({ next, 0 });
				}
			}
		}
		for (uint64_t address : done) { // what follows a block is done before it, but for a loop's beginning
			Block& block = blocks[address];
			uint64_t longest = 0;
			for (uint64_t next : block.next) {
				longest = blocks[next].loop ? longest : std::max(longest, blocks[next].most);
			}
			block.most = block.count + longest;
		}
		for (std::pair<const uint64_t, Block> const& block : blocks) {
			if (block.second.entry && code[block.second.first].kind != Kind::none) {
				uint32_t number = (uint32_t)entries.size();
				entries[block.first] = number;
			}
		}
	}

	static void follow(Instruction const& p_one, Registers& r_holds) {
		if (!p_one.writes_float) {
			return;
		}
		bool twofold = p_one.op == 0x07 ? p_one.f3 == 3 : (p_one.f7 & 1) != 0;
		bool exact = p_one.op == 0x07 || (p_one.op == 0x53 && (p_one.f7 >> 2 == 0x04 || p_one.f7 >> 2 == 0x1e));
		Holds holds = twofold ? (exact ? Holds::twofold : Holds::twofold_of_operation)
		                      : (exact ? Holds::single : Holds::single_of_operation);
		if (is_copy(p_one)) { // a copy is what it copies
			Holds from = r_holds[p_one.rs1];
			holds = twofold ? (is_single(from) ? Holds::twofold : from) : (is_single(from) ? from : Holds::single);
		}
		r_holds[p_one.rd] = holds;
	}
	static bool is_copy(Instruction const& p_one) {
		return p_one.op == 0x53 && p_one.f7 >> 2 == 0x04 && p_one.f3 == 0 && p_one.rs1 == p_one.rs2;
	}

	void find_floats() {
		// Where a register is read as a single before it is written, an entry looks whether one is there.
		bool changed = true;
		while (changed) {
			changed = false;
			for (std::map<uint64_t, Block>::reverse_iterator each = blocks.rbegin(); each != blocks.rend(); ++each) {
				Block& block = each->second;
				std::vector<bool> wants(32, false);
				for (uint64_t next : block.next) {
					for (size_t index = 0; index < 32; index++) {
						wants[index] = wants[index] || blocks[next].wants_single[index];
					}
				}
				for (size_t place = block.first + block.count; place-- > block.first;) {
					Instruction const& one = code[place];
					if (one.writes_float) {
						wants[one.rd] = false;
					}
					for (int index = 0; index < 3; index++) {
						if (one.reads[index] == Read::single) {
							wants[one.source(index)] = true;
						}
					}
				}
				changed = changed || wants != block.wants_single;
				block.wants_single = wants;
			}
		}
		for (std::pair<const uint64_t, Block>& each : blocks) {
			each.second.in.assign(32, Holds::nothing_yet);
			for (size_t index = 0; index < 32 && each.second.entry; index++) {
				each.second.in[index] = each.second.wants_single[index] ? Holds::single : Holds::twofold;
			}
		}
		changed = true;
		while (changed) {
			changed = false;
			for (std::pair<const uint64_t, Block>& each : blocks) {
				Registers holds = each.second.in;
				for (size_t place = 0; place < each.second.count; place++) {
					follow(code[each.second.first + place], holds);
				}
				for (uint64_t next : each.second.next) {
					for (size_t index = 0; index < 32; index++) {
						Holds met = meet(blocks[next].in[index], holds[index]);
						changed = changed || met != blocks[next].in[index];
						blocks[next].in[index] = met;
					}
				}
			}
		}
		for (Instruction const& one : code) {
			if (one.kind == Kind::none) {
				continue;
			}
			bool float_operands =
			    one.op == 0x43 || one.op == 0x47 || one.op == 0x4b || one.op == 0x4f || one.op == 0x53;
			for (int index = 0; index < 3; index++) {
				if (one.reads[index] != Read::none) {
					floats |= 1u << one.source(index);
				}
			}
			(one.writes_float ? floats : integers) |= 1u << one.rd;
			if (float_operands ? one.op == 0x53 && (one.f7 >> 2 == 0x1a || one.f7 >> 2 == 0x1e)
			                   : one.op != 0x37 && one.op != 0x17 && one.op != 0x6f && one.op != 0x0f) {
				integers |= 1u << one.rs1;
			}
			if (one.op == 0x33 || one.op == 0x3b || one.op == 0x23 || one.op == 0x63) {
				integers |= 1u << one.rs2;
			}
		}
		integers &= ~1u;
	}

	static constexpr uint32_t STACK = 2;
	Check::Range stack;

	static bool writes_integer(Instruction const& p_one) {
		return !p_one.writes_float && p_one.rd != 0 && p_one.kind != Kind::none && p_one.kind != Kind::store &&
		       p_one.kind != Kind::branch;
	}

	void find_checks() {
		for (Instruction const& one : code) {
			if ((one.kind == Kind::load || one.kind == Kind::store) && one.rs1 == STACK) {
				stack.add(one.immediate, one.immediate + (1 << (one.f3 & 3)), one.kind == Kind::store);
			}
		}
		// The stack register is known to be inside after a check, until it is written; at a block, when it is on every
		// way there. An entry checks it.
		bool changed = true;
		while (changed) {
			changed = false;
			for (std::pair<const uint64_t, Block>& each : blocks) {
				bool checked = group(each.second);
				for (uint64_t next : each.second.next) {
					if (!checked && blocks[next].stack_checked) {
						blocks[next].stack_checked = false;
						changed = true;
					}
				}
			}
		}
	}
	bool group(Block& r_block) const {
		bool checked = r_block.stack_checked;
		std::set<uint32_t> written; // since the last check
		r_block.checks.assign(1, Check{});
		for (size_t place = 0; place < r_block.count; place++) {
			Instruction const& one = code[r_block.first + place];
			if ((one.kind == Kind::load || one.kind == Kind::store) && !(one.rs1 == STACK && checked)) {
				if (written.count(one.rs1) != 0) {
					r_block.checks.push_back(Check{ place, {} });
					written.clear();
				}
				Check::Range& range = r_block.checks.back().registers[one.rs1];
				if (one.rs1 == STACK) {
					range = stack;
					checked = true;
				} else {
					range.add(one.immediate, one.immediate + (1 << (one.f3 & 3)), one.kind == Kind::store);
				}
			}
			if (writes_integer(one)) {
				written.insert(one.rd);
				checked = checked && one.rd != STACK;
			}
		}
		return checked;
	}

	// ---- writing ----

	static std::string outside(uint32_t p_register, Check::Range const& p_range) {
		return text("%s + 0x%llxull - %s > %s - %lld",
		            integer(p_register).c_str(),
		            (unsigned long long)p_range.least,
		            p_range.stores ? "written_from" : "base",
		            p_range.stores ? "written_bytes" : "arena_bytes",
		            (long long)(p_range.end - p_range.least));
	}

	std::string label(uint64_t p_address) const { return text("at_%llx", (unsigned long long)p_address); }
	static std::string exact(Holds p_holds, uint32_t p_register) {
		switch (p_holds) {
		case Holds::single:
			return text("box(s%u)", p_register);
		case Holds::single_of_operation:
			return text("box(canonical(s%u))", p_register);
		case Holds::twofold_of_operation:
			return text("canonical(d%u)", p_register);
		default:
			return text("d%u", p_register);
		}
	}
	// What it takes to go from one set of variables to another.
	std::string converted(Registers const& p_from, Registers const& p_to) const {
		std::string out;
		for (uint32_t index = 0; index < 32; index++) {
			Holds from = p_from[index], to = p_to[index];
			if ((floats >> index & 1) == 0 || from == to || from == Holds::nothing_yet) {
				continue;
			}
			if (is_single(to)) {
				out += text("s%u = canonical(s%u); ", index, index);
			} else {
				out += text("d%u = %s; ", index, exact(from, index).c_str());
			}
		}
		return out;
	}
	std::string leave(Registers const& p_holds, uint64_t p_count, std::string const& p_address) const {
		return converted(p_holds, Registers(32, Holds::twofold)) +
		       (p_count != 0 ? text("n += %llu; ", (unsigned long long)p_count) : "") + "pc = " + p_address +
		       "; goto out;";
	}
	std::string go(Registers const& p_holds, uint64_t p_address) const {
		if (!within(p_address)) {
			return leave(p_holds, 0, text("0x%llx", (unsigned long long)p_address));
		}
		return converted(p_holds, blocks.at(p_address).in) + "goto " + label(p_address) + ";";
	}
	static std::string integer(uint32_t p_register) { return p_register == 0 ? "0ull" : text("x%u", p_register); }
	static std::string single(Registers const& p_holds, uint32_t p_register) {
		return is_single(p_holds[p_register]) ? text("s%u", p_register)
		                                      : "unbox(" + exact(p_holds[p_register], p_register) + ")";
	}
	static std::string twofold(Registers const& p_holds, uint32_t p_register) {
		return is_single(p_holds[p_register]) ? exact(p_holds[p_register], p_register) : text("d%u", p_register);
	}
	static std::string single_exact(Registers const& p_holds, uint32_t p_register) {
		return p_holds[p_register] == Holds::single_of_operation ? text("canonical(s%u)", p_register)
		                                                         : single(p_holds, p_register);
	}

	std::string access(Instruction const& p_one, Registers const& p_holds) const {
		static char const* const TYPES[] = { "int8_t",  "int16_t",  "int32_t", "uint64_t",
			                                 "uint8_t", "uint16_t", "uint32_t" };
		bool is_float = p_one.op == 0x07 || p_one.op == 0x27;
		int width = 1 << (p_one.f3 & 3);
		std::string at =
		    text("(uint8_t*)(host + %s + 0x%llxull)", integer(p_one.rs1).c_str(), (unsigned long long)p_one.immediate);
		if (plant == "bounds") { // somewhere else, so that the process lives
			at = text("(arena + (%s + 0x%llxull - base) %% (arena_bytes - 8))",
			          integer(p_one.rs1).c_str(),
			          (unsigned long long)p_one.immediate);
		}
		if (p_one.kind == Kind::store) {
			std::string value = is_float ? (width == 4 ? "bits_of(" + single_exact(p_holds, p_one.rs2) + ")"
			                                           : "bits_of(" + exact(p_holds[p_one.rs2], p_one.rs2) + ")")
			                             : text("(uint%d_t)", width * 8) + integer(p_one.rs2);
			return "store(" + at + ", " + value + ");";
		}
		if (is_float) {
			return width == 4 ? text("s%u = single_of(load<uint32_t>(%s));", p_one.rd, at.c_str())
			                  : text("d%u = double_of(load<uint64_t>(%s));", p_one.rd, at.c_str());
		}
		return p_one.rd == 0 ? ""
		                     : text("x%u = (uint64_t)(int64_t)load<%s>(%s);", p_one.rd, TYPES[p_one.f3], at.c_str());
	}

	std::string integer_operation(Instruction const& p_one) const {
		std::string a = integer(p_one.rs1), b = integer(p_one.rs2), aw = "(uint32_t)" + a, bw = "(uint32_t)" + b;
		bool immediate = p_one.op == 0x13 || p_one.op == 0x1b, wide = p_one.op == 0x13 || p_one.op == 0x33;
		if (immediate) {
			b = text("0x%llxull", (unsigned long long)p_one.immediate);
			bw = text("0x%xu", (uint32_t)p_one.immediate);
		}
		if (!immediate && p_one.f7 == 1) {
			static char const* const WIDE[] = { "",       "high_signed",     "high_mixed", "high_unsigned",
				                                "divide", "divide_unsigned", "remain",     "remain_unsigned" };
			static char const* const WORD[] = {
				"", "", "", "", "divide_word", "divide_word_unsigned", "remain_word", "remain_word_unsigned"
			};
			if (p_one.f3 == 0) {
				return wide ? a + " * " + b : "word(" + aw + " * " + bw + ")";
			}
			return std::string(wide ? WIDE[p_one.f3] : WORD[p_one.f3]) + "(" + (wide ? a + ", " + b : aw + ", " + bw) +
			       ")";
		}
		bool other = (p_one.raw >> 30 & 1) != 0 && (p_one.f3 == 5 || (p_one.f3 == 0 && !immediate));
		std::string shift = immediate ? text("%lld", (long long)(p_one.immediate & (wide ? 63 : 31)))
		                              : "(" + b + (wide ? " & 63)" : " & 31)");
		if (!wide) {
			switch (p_one.f3) {
			case 0:
				return "word(" + aw + (other ? " - " : " + ") + bw + ")";
			case 1:
				return "word(" + aw + " << " + shift + ")";
			default:
				return other ? "word((uint32_t)((int32_t)" + a + " >> " + shift + "))"
				             : "word(" + aw + " >> " + shift + ")";
			}
		}
		switch (p_one.f3) {
		case 0:
			return a + (other ? " - " : " + ") + b;
		case 1:
			return a + " << " + shift;
		case 2:
			return "(uint64_t)((int64_t)" + a + " < (int64_t)" + b + ")";
		case 3:
			return "(uint64_t)(" + a + " < " + b + ")";
		case 4:
			return a + " ^ " + b;
		case 5:
			return other ? "(uint64_t)((int64_t)" + a + " >> " + shift + ")" : a + " >> " + shift;
		case 6:
			return a + " | " + b;
		default:
			return a + " & " + b;
		}
	}

	std::string float_operation(Instruction const& p_one, Registers const& p_holds) const {
		bool wide = (p_one.f7 & 1) != 0;
		std::string result = text("%c%u = ", wide ? 'd' : 's', p_one.rd);
		std::string (*read)(Registers const&, uint32_t) = wide ? twofold : single;
		if (p_one.op != 0x53) {
			bool negate_product = p_one.op == 0x4b || p_one.op == 0x4f,
			     negate_addend = p_one.op == 0x47 || p_one.op == 0x4f;
			return result + (wide ? "__builtin_fma(" : "__builtin_fmaf(") + (negate_product ? "-" : "") +
			       read(p_holds, p_one.rs1) + ", " + read(p_holds, p_one.rs2) + ", " + (negate_addend ? "-" : "") +
			       read(p_holds, p_one.rs3) + ");";
		}
		uint32_t function = p_one.f7 >> 2;
		std::string a = text("x%u", p_one.rd);
		switch (function) {
		case 0:
		case 1:
		case 2:
		case 3: {
			char const* sign = plant == "opcode" && function == 0 ? "-"
			                   : function == 0                    ? "+"
			                   : function == 1                    ? "-"
			                   : function == 2                    ? "*"
			                                                      : "/";
			return result + read(p_holds, p_one.rs1) + " " + sign + " " + read(p_holds, p_one.rs2) + ";";
		}
		case 0x0b:
			return result + (wide ? "__builtin_sqrt(" : "__builtin_sqrtf(") + read(p_holds, p_one.rs1) + ");";
		case 0x04: {
			if (is_copy(p_one)) {
				if (wide) {
					return result +
					       (is_single(p_holds[p_one.rs1]) ? exact(p_holds[p_one.rs1], p_one.rs1)
					                                      : text("d%u", p_one.rs1)) +
					       ";";
				}
				return result + single(p_holds, p_one.rs1) + ";";
			}
			std::string one =
			    "bits_of(" + (wide ? exact(p_holds[p_one.rs1], p_one.rs1) : single_exact(p_holds, p_one.rs1)) + ")";
			std::string other =
			    "bits_of(" + (wide ? exact(p_holds[p_one.rs2], p_one.rs2) : single_exact(p_holds, p_one.rs2)) + ")";
			std::string mask = wide ? "0x8000000000000000ull" : "0x80000000u",
			            from = wide ? "double_of(" : "single_of(";
			if (p_one.rs1 == p_one.rs2) {
				return result + from + one + (p_one.f3 == 1 ? " ^ " + mask : " & ~" + mask) + ");";
			}
			std::string sign = p_one.f3 == 0   ? "(" + other + " & " + mask + ")"
			                   : p_one.f3 == 1 ? "(~" + other + " & " + mask + ")"
			                                   : "((" + one + " ^ " + other + ") & " + mask + ")";
			return result + from + "(" + one + " & ~" + mask + ") | " + sign + ");";
		}
		case 0x05:
			return result + (p_one.f3 == 0 ? "lesser" : "greater") + "(r_machine, " + read(p_holds, p_one.rs1) + ", " +
			       read(p_holds, p_one.rs2) + ");";
		case 0x08:
			return result + (wide ? "(double)" + single(p_holds, p_one.rs1) : "(float)" + twofold(p_holds, p_one.rs1)) +
			       ";";
		case 0x14:
			if (p_one.rd == 0) {
				a = "compared";
			}
			return a + " = (uint64_t)(" + read(p_holds, p_one.rs1) +
			       (p_one.f3 == 0   ? " <= "
			        : p_one.f3 == 1 ? " < "
			                        : " == ") +
			       read(p_holds, p_one.rs2) + ");" + (p_one.rd == 0 ? " asm volatile(\"\" : : \"r\"(compared));" : "");
		case 0x18:
			return (p_one.rd == 0 ? "(void)" : a + " = ") + "to_integer(r_machine, " + read(p_holds, p_one.rs1) +
			       text(", %uu, %s, %s);",
			            p_one.f3,
			            (p_one.rs2 & 1) != 0 ? "true" : "false",
			            (p_one.rs2 & 2) != 0 ? "true" : "false");
		case 0x1a: {
			static char const* const FROM[] = { "int32_t", "uint32_t", "int64_t", "uint64_t" };
			return result + (wide ? "(double)(" : "(float)(") + FROM[p_one.rs2 & 3] + ")" + integer(p_one.rs1) + ";";
		}
		case 0x1c:
			if (p_one.rd == 0) {
				return "";
			}
			if (wide) {
				return a + " = bits_of(" + exact(p_holds[p_one.rs1], p_one.rs1) + ");";
			}
			return a + " = word((uint32_t)bits_of(" +
			       (is_single(p_holds[p_one.rs1]) ? single_exact(p_holds, p_one.rs1)
			                                      : exact(p_holds[p_one.rs1], p_one.rs1)) +
			       "));";
		default:
			return result + (wide ? "double_of(" + integer(p_one.rs1) : "single_of((uint32_t)" + integer(p_one.rs1)) +
			       ");";
		}
	}

	void write(FILE* r_out, char const* p_guest, size_t p_place) const {
		static char const* const COMPARED[] = { "==", "!=", "", "", "<", ">=", "<", ">=" };
		std::fprintf(r_out,
		             "// %s\nbool %s_%zx(FlowRV& r_machine, uint32_t p_entry, uint64_t p_limit) {\n",
		             name.c_str(),
		             p_guest,
		             p_place);
		std::fprintf(
		    r_out,
		    "\tuint8_t* const arena = r_machine.mem.data();\n\tuint64_t const base = r_machine.memBase, arena_bytes = "
		    "r_machine.mem.size();\n"
		    "\tuint64_t const host = (uint64_t)arena - base;\n\tuint64_t const written_from = TEXT_HIGH, written_bytes "
		    "= arena_bytes - (TEXT_HIGH - base);\n"
		    "\tuint64_t n = r_machine.instrs, pc = 0, at = 0, compared = 0;\n\tuint64_t const began = n;\n\t(void)at; "
		    "(void)compared; (void)host; (void)arena; (void)arena_bytes; (void)written_bytes; (void)written_from;\n");
		for (uint32_t index = 1; index < 32; index++) {
			if ((integers >> index & 1) != 0) {
				std::fprintf(r_out, "\tuint64_t x%u = (uint64_t)r_machine.x[%u];\n", index, index);
			}
		}
		for (uint32_t index = 0; index < 32; index++) {
			if ((floats >> index & 1) != 0) {
				std::fprintf(r_out,
				             "\tdouble d%u = double_of(r_machine.fpr[%u]);\n\tfloat s%u = low_single(d%u);\n",
				             index,
				             index,
				             index,
				             index);
			}
		}
		std::fprintf(r_out, "\tswitch (p_entry) {\n");
		for (std::pair<const uint64_t, uint32_t> const& entry : entries) {
			std::string unboxed = stack.end > stack.least ? outside(STACK, stack) : "";
			for (uint32_t index = 0; index < 32; index++) {
				if ((floats >> index & 1) != 0 && is_single(blocks.at(entry.first).in[index])) {
					unboxed += text("%s!boxed(d%u)", unboxed.empty() ? "" : " || ", index);
				}
			}
			std::fprintf(r_out, "\tcase %u:\n", entry.second);
			if (!unboxed.empty()) {
				std::fprintf(r_out, "\t\tif (%s) { return false; }\n", unboxed.c_str());
			}
			std::fprintf(r_out, "\t\tgoto %s;\n", label(entry.first).c_str());
		}
		std::fprintf(r_out, "\tdefault:\n\t\treturn false;\n\t}\n");
		bool miscounted = plant != "count";
		for (std::pair<const uint64_t, Block> const& each : blocks) {
			Block const& block = each.second;
			std::fprintf(r_out, "%s:\n", label(each.first).c_str());
			if (block.in[0] == Holds::nothing_yet) { // nothing of the function comes here
				std::fprintf(r_out, "\t__builtin_unreachable();\n");
				continue;
			}
			Registers holds = block.in;
			if (block.loop) {
				std::fprintf(r_out,
				             "\tif (__builtin_expect(p_limit - n < %llu, 0)) { %s }\n",
				             (unsigned long long)block.most,
				             leave(holds, 0, text("0x%llx", (unsigned long long)each.first)).c_str());
			}
			std::vector<bool> unread(32, false);
			std::vector<Check>::const_iterator check = block.checks.begin();
			for (size_t place = 0; place < block.count; place++) {
				Instruction const& one = code[block.first + place];
				if (check != block.checks.end() && check->place == place) {
					std::string outside_any;
					for (std::pair<const uint32_t, Check::Range> const& range : check->registers) {
						outside_any += (outside_any.empty() ? "" : " || ") + outside(range.first, range.second);
					}
					if (!outside_any.empty() && plant != "bounds") {
						std::fprintf(r_out,
						             "\tif (__builtin_expect(%s, 0)) { %s }\n",
						             outside_any.c_str(),
						             leave(holds, place, text("0x%llx", (unsigned long long)one.address)).c_str());
					}
					++check;
				}
				uint64_t counted = place + 1;
				if (!miscounted && place + 1 == block.count && block.loop) {
					counted--;
					miscounted = true;
				}
				bool last = place + 1 == block.count;
				for (int index = 0; index < 3; index++) {
					if (one.reads[index] != Read::none) {
						unread[one.source(index)] = false;
					}
				}
				if (one.writes_float) {
					if (unread[one.rd]) {
						std::fprintf(r_out, "\tkeep(%c%u);\n", is_single(holds[one.rd]) ? 's' : 'd', one.rd);
					}
					unread[one.rd] = one.op != 0x07;
				}
				std::string out;
				switch (one.kind) {
				case Kind::none:
					out = leave(holds, place, text("0x%llx", (unsigned long long)one.address));
					break;
				case Kind::load:
				case Kind::store:
					out = access(one, holds);
					break;
				case Kind::plain:
					if (one.op == 0x0f || (!one.writes_float && one.op != 0x53 && one.rd == 0)) {
						break;
					}
					if (one.op == 0x37 || one.op == 0x17) {
						out = text("x%u = 0x%llxull;",
						           one.rd,
						           (unsigned long long)one.immediate + (one.op == 0x17 ? one.address : 0));
					} else if (one.op == 0x13 || one.op == 0x1b || one.op == 0x33 || one.op == 0x3b) {
						out = text("x%u = ", one.rd) + integer_operation(one) + ";";
					} else {
						out = float_operation(one, holds);
					}
					break;
				case Kind::branch: {
					bool is_signed = one.f3 == 4 || one.f3 == 5;
					char const* as = is_signed ? "(int64_t)" : "";
					out = text("n += %llu; if (%s%s %s %s%s) { ",
					           (unsigned long long)counted,
					           as,
					           integer(one.rs1).c_str(),
					           COMPARED[one.f3],
					           as,
					           integer(one.rs2).c_str()) +
					      go(holds, one.target()) + " }";
					break;
				}
				case Kind::jump:
					out = text("n += %llu; ", (unsigned long long)counted);
					if (one.rd != 0) {
						out += text("x%u = 0x%llxull; ", one.rd, (unsigned long long)one.next()) +
						       leave(holds, 0, text("0x%llx", (unsigned long long)one.target()));
					} else {
						out += go(holds, one.target());
					}
					break;
				case Kind::jump_register:
					out = text("n += %llu; at = (%s + 0x%llxull) & ~1ull; ",
					           (unsigned long long)counted,
					           integer(one.rs1).c_str(),
					           (unsigned long long)one.immediate);
					if (one.rd != 0) {
						out += text("x%u = 0x%llxull; ", one.rd, (unsigned long long)one.next());
					}
					out += leave(holds, 0, "at");
					break;
				}
				if (!out.empty()) {
					std::fprintf(r_out, "\t%s\n", out.c_str());
				}
				follow(one, holds);
				if (last && (one.kind == Kind::plain || one.kind == Kind::load || one.kind == Kind::store)) {
					std::fprintf(r_out, "\tn += %llu;\n", (unsigned long long)counted);
				}
				if (last && one.kind != Kind::none && one.kind != Kind::jump && one.kind != Kind::jump_register) {
					std::fprintf(r_out, "\t%s\n", go(holds, one.next()).c_str());
				}
			}
		}
		std::fprintf(r_out, "out:\n");
		for (uint32_t index = 1; index < 32; index++) {
			if ((integers >> index & 1) != 0) {
				std::fprintf(r_out, "\tr_machine.x[%u] = (int64_t)x%u;\n", index, index);
			}
		}
		for (uint32_t index = 0; index < 32; index++) {
			if ((floats >> index & 1) != 0) {
				std::fprintf(r_out, "\tr_machine.fpr[%u] = bits_of(d%u);\n", index, index);
			}
		}
		std::fprintf(r_out, "\tr_machine.instrs = n;\n\tr_machine.pc = pc;\n\treturn n != began;\n}\n\n");
	}
};

} // namespace

int main(int p_count, char** p_arguments) {
	Elf elf;
	if (p_count < 6 || !elf.read(p_arguments[1])) {
		std::fprintf(stderr, "guest_translator GUEST_ELF FUNCTIONS NAME DIRECTORY PARTS [opcode|count|bounds]\n");
		return 2;
	}
	plant = p_count > 6 ? p_arguments[6] : "";
	std::vector<Function> functions;
	std::set<uint64_t> taken;
	std::ifstream names(p_arguments[2]);
	bool missing = false;
	for (std::string name; std::getline(names, name);) {
		if (name.empty() || name[0] == '#') {
			continue;
		}
		if (elf.functions.count(name) == 0) {
			std::fprintf(stderr, "guest_translator: the guest has no function %s\n", name.c_str());
			missing = true;
			continue;
		}
		for (std::pair<uint64_t, uint64_t> const& place : elf.functions[name]) {
			if (taken.insert(place.first).second) {
				functions.emplace_back(elf, name, place.first, place.second);
			}
		}
	}
	if (missing || functions.empty()) {
		return 1;
	}
	netphys::Sha256 hash;
	hash.update(elf.bytes.data(), elf.bytes.size());
	uint8_t digest[32];
	hash.finish(digest);
	std::string name;
	for (uint8_t byte : digest) {
		name += text("%02x", byte);
	}
	char const* guest = p_arguments[3];
	std::string heading =
	    text("// Written by fdbserver/netphys/tools/guest_translator.cpp from a guest's ELF. Not to be edited.\n"
	         "#include \"fdbserver/netphys/GuestNative.h\"\n\nnamespace netphys::guest_native {\n\n"
	         "[[maybe_unused]] constexpr uint64_t TEXT_HIGH = 0x%llx;\n\n",
	         (unsigned long long)elf.text_high);
	std::string end = "} // namespace netphys::guest_native\n";
	// The largest first, each to the part that has least.
	std::vector<size_t> by_size(functions.size());
	for (size_t index = 0; index < by_size.size(); index++) {
		by_size[index] = index;
	}
	std::stable_sort(by_size.begin(), by_size.end(), [&functions](size_t p_one, size_t p_other) {
		return functions[p_one].code.size() > functions[p_other].code.size();
	});
	std::vector<size_t> held((size_t)std::max(1, std::atoi(p_arguments[5])), 0);
	std::vector<FILE*> parts;
	for (size_t part = 0; part <= held.size(); part++) {
		std::string path =
		    std::string(p_arguments[4]) + "/" + guest + (part == 0 ? "" : "_" + std::to_string(part)) + ".cpp";
		parts.push_back(std::fopen(path.c_str(), "wb"));
		if (parts.back() == nullptr) {
			std::fprintf(stderr, "guest_translator: %s can't be written\n", path.c_str());
			return 1;
		}
		std::fputs(heading.c_str(), parts.back());
	}
	for (size_t index : by_size) {
		size_t part = (size_t)(std::min_element(held.begin(), held.end()) - held.begin());
		held[part] += functions[index].code.size();
		functions[index].write(parts[part + 1], guest, functions[index].code.front().address);
	}
	FILE* table = parts[0];
	for (size_t index = 0; index < functions.size(); index++) {
		std::fprintf(table,
		             "bool %s_%zx(FlowRV& r_machine, uint32_t p_entry, uint64_t p_limit);\n",
		             guest,
		             (size_t)functions[index].code.front().address);
	}
	std::fprintf(table, "\nstatic constexpr FlowRV::NativeEntry %s_entries[] = {\n", guest);
	size_t entries = 0;
	for (size_t index = 0; index < functions.size(); index++) {
		for (std::pair<const uint64_t, uint32_t> const& entry : functions[index].entries) {
			entries++;
			std::fprintf(table,
			             "\t{ 0x%llx, %s_%zx, %u, %llu },\n",
			             (unsigned long long)entry.first,
			             guest,
			             (size_t)functions[index].code.front().address,
			             entry.second,
			             (unsigned long long)functions[index].blocks.at(entry.first).most);
		}
	}
	if (entries > 0xffff) {
		std::fprintf(stderr, "guest_translator: more places to enter at than FlowRV::NativeProgram can number\n");
		return 1;
	}
	std::fprintf(table,
	             "};\nextern FlowRV::NativeGuest const %s;\nFlowRV::NativeGuest const %s = { \"%s\", 0x%llx, 0x%llx, "
	             "%s_entries, %zu };\n\n",
	             guest,
	             guest,
	             name.c_str(),
	             (unsigned long long)elf.text_low,
	             (unsigned long long)elf.text_high,
	             guest,
	             entries);
	for (FILE* part : parts) {
		std::fputs(end.c_str(), part);
		if (std::fclose(part) != 0) {
			return 1;
		}
	}
	return 0;
}
